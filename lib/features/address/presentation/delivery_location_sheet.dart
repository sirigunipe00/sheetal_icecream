import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:sheetal_icecream/core/theme/app_colors.dart';
import 'package:sheetal_icecream/core/widgets/ice_cream_loader.dart';
import 'package:sheetal_icecream/data/models/user_address.dart';
import 'package:sheetal_icecream/features/address/presentation/address_form_sheet.dart';
import 'package:sheetal_icecream/features/auth/presentation/auth_bottom_sheet.dart';
import 'package:sheetal_icecream/features/catalog/cubit/catalog_cubit.dart';
import 'package:sheetal_icecream/services/device_location.dart';
import 'package:sheetal_icecream/services/supabase_service.dart';

/// Blinkit / Instamart-style delivery location picker shown from Home header.
class DeliveryLocationSheet extends StatefulWidget {
  const DeliveryLocationSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => BlocProvider.value(
        value: context.read<CatalogCubit>(),
        child: const DeliveryLocationSheet(),
      ),
    );
  }

  @override
  State<DeliveryLocationSheet> createState() => _DeliveryLocationSheetState();
}

class _DeliveryLocationSheetState extends State<DeliveryLocationSheet> {
  final _searchCtrl = TextEditingController();
  List<UserAddress> _addresses = [];
  bool _loadingAddresses = false;
  bool _locatingGps = false;
  bool _searchingLocation = false;
  String? _searchError;

  @override
  void initState() {
    super.initState();
    if (SupabaseService.instance.isSignedIn) {
      _loadAddresses();
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _searchAndSelectLocation() async {
    final query = _searchCtrl.text.trim();
    if (query.isEmpty) return;
    setState(() {
      _searchingLocation = true;
      _searchError = null;
    });
    final coords = await DeviceLocation.geocodeAddress(query);
    if (!mounted) return;
    if (coords == null) {
      setState(() {
        _searchingLocation = false;
        _searchError =
            'Could not find "$query". Try a city or area like "Somajiguda, Hyderabad".';
      });
      return;
    }
    final cubit = context.read<CatalogCubit>();
    await cubit.selectCustomLocation(
      label: query,
      lat: coords.lat,
      lng: coords.lng,
    );
    if (!mounted) return;
    setState(() => _searchingLocation = false);
    Navigator.of(context).pop();
  }

  Future<void> _loadAddresses() async {
    setState(() => _loadingAddresses = true);
    final list = await SupabaseService.instance.fetchAddresses();
    if (mounted) {
      setState(() {
        _addresses = list;
        _loadingAddresses = false;
      });
    }
  }

  Future<void> _useCurrentLocation() async {
    setState(() => _locatingGps = true);
    final cubit = context.read<CatalogCubit>();
    await cubit.useCurrentGpsLocation();
    if (!mounted) return;
    setState(() => _locatingGps = false);
    Navigator.of(context).pop();
  }

  Future<void> _pickAddress(UserAddress address) async {
    final cubit = context.read<CatalogCubit>();
    Navigator.of(context).pop();
    await cubit.selectDeliveryAddress(address);
  }

  Future<void> _addNewAddress() async {
    final added = await AddressFormSheet.show(
      context,
      forceDefault: _addresses.isEmpty,
    );
    if (added != null && mounted) {
      await _pickAddress(added);
    }
  }

  Future<void> _signInToSeeAddresses() async {
    final ok = await AuthBottomSheet.requireAuth(
      context,
      title: 'Sign in for saved addresses',
      subtitle: 'Pick your saved delivery address for faster checkout',
      onAuthenticated: () {},
    );
    if (ok && mounted) {
      await _loadAddresses();
    }
  }

  IconData _iconForLabel(String label) {
    switch (label.trim().toLowerCase()) {
      case 'home':
        return Icons.home_rounded;
      case 'work':
      case 'office':
        return Icons.work_rounded;
      default:
        return Icons.location_on_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isSignedIn = SupabaseService.instance.isSignedIn;
    final selectedAddressId =
        context.watch<CatalogCubit>().state.selectedAddress?.id;
    final maxHeight = MediaQuery.of(context).size.height * 0.82;

    return Container(
      constraints: BoxConstraints(maxHeight: maxHeight),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Drag handle
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(top: 10, bottom: 12),
                decoration: BoxDecoration(
                  color: AppColors.linePink,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),

            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 12, 10),
              child: Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.location_on_rounded,
                      color: AppColors.primary,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Select Delivery Location',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: AppColors.royalPurple,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Store availability updates for your chosen location',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.softMuted,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(
                      Icons.close_rounded,
                      color: AppColors.softMuted,
                    ),
                  ),
                ],
              ),
            ),

            // Search area / city input (Blinkit / Instamart style)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: _searchCtrl,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => _searchAndSelectLocation(),
                    decoration: InputDecoration(
                      hintText: 'Search area, city or pincode (e.g. Hyderabad)',
                      hintStyle: const TextStyle(
                        fontSize: 13,
                        color: AppColors.softMuted,
                      ),
                      prefixIcon: const Icon(
                        Icons.search_rounded,
                        color: AppColors.primary,
                        size: 20,
                      ),
                      suffixIcon: _searchingLocation
                          ? const Padding(
                              padding: EdgeInsets.all(12),
                              child: IceCreamLoader.small(size: 18),
                            )
                          : IconButton(
                              onPressed: _searchAndSelectLocation,
                              icon: const Icon(
                                Icons.arrow_forward_rounded,
                                color: AppColors.primary,
                                size: 20,
                              ),
                              tooltip: 'Set location',
                            ),
                      filled: true,
                      fillColor: const Color(0xFFFFF8FC),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 11,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(color: AppColors.linePink),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(color: AppColors.linePink),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(
                          color: AppColors.primary,
                          width: 1.5,
                        ),
                      ),
                    ),
                  ),
                  if (_searchError != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      _searchError!,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: Color(0xFFB91C1C),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),

            // Quick serviceable cities chips (so users outside range can switch in 1 tap)
            Builder(
              builder: (context) {
                final stores = context.watch<CatalogCubit>().state.stores;
                final cityToStore = <String, ({String city, double lat, double lng})>{};
                for (final s in stores) {
                  final c = s.city.trim();
                  if (c.isNotEmpty &&
                      s.latitude != null &&
                      s.longitude != null) {
                    cityToStore.putIfAbsent(
                      c.toLowerCase(),
                      () => (city: c, lat: s.latitude!, lng: s.longitude!),
                    );
                  }
                }
                if (cityToStore.isEmpty) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'AVAILABLE DELIVERY CITIES',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.7,
                          color: AppColors.softMuted,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          for (final entry in cityToStore.values)
                            ActionChip(
                              avatar: const Icon(
                                Icons.storefront_rounded,
                                size: 15,
                                color: AppColors.primary,
                              ),
                              label: Text(
                                entry.city,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.royalPurple,
                                ),
                              ),
                              backgroundColor: const Color(0xFFFFF2F8),
                              side: const BorderSide(color: AppColors.linePink),
                              onPressed: () async {
                                final cubit = context.read<CatalogCubit>();
                                Navigator.of(context).pop();
                                await cubit.selectCustomLocation(
                                  label: entry.city,
                                  lat: entry.lat,
                                  lng: entry.lng,
                                );
                              },
                            ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),

            // Use Current GPS Location CTA
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 2, 20, 12),
              child: Material(
                color: const Color(0xFFFFF6FA),
                borderRadius: BorderRadius.circular(14),
                child: InkWell(
                  onTap: _locatingGps ? null : _useCurrentLocation,
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: selectedAddressId == null
                            ? AppColors.primary
                            : AppColors.linePink,
                        width: selectedAddressId == null ? 1.5 : 1,
                      ),
                    ),
                    child: Row(
                      children: [
                        _locatingGps
                            ? const IceCreamLoader.small(size: 20)
                            : const Icon(
                                Icons.my_location_rounded,
                                color: AppColors.primary,
                                size: 20,
                              ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _locatingGps
                                    ? 'Detecting current location…'
                                    : 'Use Current Location',
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.primary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              const Text(
                                'Detect via GPS & match nearest store',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: AppColors.softMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (selectedAddressId == null)
                          const Icon(
                            Icons.check_circle_rounded,
                            size: 20,
                            color: AppColors.primary,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

            const Divider(height: 1, color: AppColors.linePink),

            // Saved Addresses section
            if (!isSignedIn)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF8FC),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppColors.linePink),
                  ),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Saved Addresses',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                                color: AppColors.royalPurple,
                              ),
                            ),
                            SizedBox(height: 4),
                            Text(
                              'Sign in to view and choose your saved delivery addresses.',
                              style: TextStyle(
                                fontSize: 12,
                                color: AppColors.softMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      FilledButton(
                        onPressed: _signInToSeeAddresses,
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        child: const Text(
                          'Sign In',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                ),
              )
            else ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 16, 6),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'SAVED ADDRESSES',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.7,
                        color: AppColors.softMuted,
                      ),
                    ),
                    TextButton.icon(
                      onPressed: _addNewAddress,
                      style: TextButton.styleFrom(
                        foregroundColor: AppColors.primary,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      icon: const Icon(Icons.add_rounded, size: 17),
                      label: const Text(
                        'Add New',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (_loadingAddresses)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 32),
                  child: Center(
                    child: IceCreamLoader(label: 'Loading addresses…'),
                  ),
                )
              else if (_addresses.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
                  child: Column(
                    children: [
                      const Text(
                        'No saved addresses yet',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: AppColors.royalPurple,
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Add your Home or Work address for one-tap delivery.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.softMuted,
                        ),
                      ),
                      const SizedBox(height: 14),
                      FilledButton.icon(
                        onPressed: _addNewAddress,
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        icon: const Icon(Icons.add_location_alt_rounded, size: 18),
                        label: const Text(
                          'Add Delivery Address',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                )
              else
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    padding: const EdgeInsets.fromLTRB(20, 6, 20, 20),
                    itemCount: _addresses.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final addr = _addresses[index];
                      final isSelected = addr.id == selectedAddressId;

                      return Material(
                        color: isSelected
                            ? const Color(0xFFFFF2F8)
                            : Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        child: InkWell(
                          onTap: () => _pickAddress(addr),
                          borderRadius: BorderRadius.circular(14),
                          child: Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: isSelected
                                    ? AppColors.primary
                                    : AppColors.linePink,
                                width: isSelected ? 1.6 : 1,
                              ),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 34,
                                  height: 34,
                                  decoration: BoxDecoration(
                                    color: isSelected
                                        ? AppColors.primary
                                        : AppColors.primary
                                            .withValues(alpha: 0.1),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Icon(
                                    _iconForLabel(addr.label),
                                    size: 18,
                                    color: isSelected
                                        ? Colors.white
                                        : AppColors.primary,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Text(
                                            addr.label,
                                            style: const TextStyle(
                                              fontSize: 14,
                                              fontWeight: FontWeight.w800,
                                              color: AppColors.deepInk,
                                            ),
                                          ),
                                          if (addr.isDefault) ...[
                                            const SizedBox(width: 6),
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 6,
                                                vertical: 2,
                                              ),
                                              decoration: BoxDecoration(
                                                color: const Color(0xFFFCE7F3),
                                                borderRadius:
                                                    BorderRadius.circular(6),
                                              ),
                                              child: const Text(
                                                'DEFAULT',
                                                style: TextStyle(
                                                  fontSize: 9.5,
                                                  fontWeight: FontWeight.w800,
                                                  color: AppColors.primary,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        addr.formattedAddress,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: AppColors.softMuted,
                                          height: 1.35,
                                        ),
                                      ),
                                      if (addr.recipientName.isNotEmpty) ...[
                                        const SizedBox(height: 4),
                                        Text(
                                          '${addr.recipientName} · ${addr.phone}',
                                          style: const TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w600,
                                            color: AppColors.royalPurple,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Icon(
                                  isSelected
                                      ? Icons.check_circle_rounded
                                      : Icons.radio_button_unchecked_rounded,
                                  size: 21,
                                  color: isSelected
                                      ? AppColors.primary
                                      : AppColors.linePink,
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
