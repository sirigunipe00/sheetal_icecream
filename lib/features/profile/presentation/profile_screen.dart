import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:sheetal_icecream/core/theme/app_colors.dart';
import 'package:sheetal_icecream/core/widgets/delivery_pin_card.dart';
import 'package:sheetal_icecream/core/widgets/ice_cream_loader.dart';
import 'package:sheetal_icecream/core/widgets/swipe_to_home.dart';
import 'package:sheetal_icecream/features/address/presentation/saved_addresses_sheet.dart';
import 'package:sheetal_icecream/features/auth/presentation/auth_bottom_sheet.dart';
import 'package:sheetal_icecream/features/profile/presentation/user_orders_screen.dart';
import 'package:sheetal_icecream/features/shell/cubit/shell_cubit.dart';
import 'package:sheetal_icecream/features/shell/cubit/shell_state.dart';
import 'package:sheetal_icecream/services/supabase_service.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  StreamSubscription<AuthState>? _authSub;
  String? _dbFullName;
  String? _dbPhone;
  String? _deliveryPin;

  User? get _currentUser {
    if (!SupabaseGate.ready) return null;
    return Supabase.instance.client.auth.currentUser;
  }

  @override
  void initState() {
    super.initState();
    _loadDbProfile();
    if (!SupabaseGate.ready) return;
    _authSub = Supabase.instance.client.auth.onAuthStateChange.listen((_) {
      _loadDbProfile();
      if (mounted) setState(() {});
    });
  }

  Future<void> _loadDbProfile() async {
    if (!SupabaseService.instance.isSignedIn) {
      if (mounted &&
          (_dbFullName != null || _dbPhone != null || _deliveryPin != null)) {
        setState(() {
          _dbFullName = null;
          _dbPhone = null;
          _deliveryPin = null;
        });
      }
      return;
    }
    final row = await SupabaseService.instance.fetchUserProfile();
    if (!mounted) return;
    final name = row?['full_name']?.toString().trim();
    final phone = row?['phone']?.toString().trim();
    var pin = row?['delivery_pin']?.toString().trim();
    setState(() {
      if (name != null && name.isNotEmpty) _dbFullName = name;
      if (phone != null && phone.isNotEmpty) _dbPhone = phone;
      if (pin != null && pin.isNotEmpty) _deliveryPin = pin;
    });
    if (pin == null || pin.isEmpty) {
      pin = await SupabaseService.instance.ensureDeliveryPin();
      if (!mounted) return;
      if (pin != null && pin.isNotEmpty) setState(() => _deliveryPin = pin);
    }
  }

  static bool _isSyntheticEmail(String? email) =>
      email != null && email.toLowerCase().endsWith('@phone.sheetal.app');

  Future<void> _openEditProfile(
    BuildContext context, {
    required String currentName,
    required String currentPhone,
    required String email,
  }) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _EditProfileSheet(
        initialName: currentName,
        initialPhone: currentPhone,
        email: email,
      ),
    );
    if (saved == true && mounted) {
      await _loadDbProfile();
      if (mounted) setState(() {});
    }
  }

  @override
  void dispose() {
    _authSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final user = _currentUser;
    final isLoggedIn = user != null;
    final metaName = (user?.userMetadata?['full_name'] as String?)?.trim() ??
        (user?.userMetadata?['display_name'] as String?)?.trim();
    final displayName = (_dbFullName != null && _dbFullName!.isNotEmpty)
        ? _dbFullName!
        : ((metaName != null && metaName.isNotEmpty)
            ? metaName
            : (isLoggedIn ? 'Sheetal customer' : 'Guest'));
    final metaPhone = (user?.userMetadata?['phone'] as String?)?.trim() ?? '';
    final phone = metaPhone.isNotEmpty ? metaPhone : (_dbPhone ?? '');
    final rawEmail = user?.email;
    final email = !isLoggedIn
        ? 'Login with your mobile number to sync your cart & track orders'
        : (_isSyntheticEmail(rawEmail) ? '' : (rawEmail ?? ''));

    return SwipeToHome(
      child: DecoratedBox(
        decoration: const BoxDecoration(gradient: AppColors.pageGradient),
        child: Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            elevation: 0,
            leading: IconButton(
              tooltip: 'Back to Home',
              onPressed: () =>
                  context.read<ShellCubit>().select(AppTab.home),
              icon: const Icon(
                Icons.arrow_back_ios_new_rounded,
                color: AppColors.royalPurple,
                size: 20,
              ),
            ),
          ),
          body: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 120),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 1. Brand Gradient Hero Card
                _ProfileHeroCard(
                  isLoggedIn: isLoggedIn,
                  displayName: displayName,
                  email: email,
                  phone: phone,
                  onEdit: isLoggedIn
                      ? () => _openEditProfile(
                            context,
                            currentName: displayName,
                            currentPhone: phone,
                            email: email,
                          )
                      : null,
                  onSignIn: () => AuthBottomSheet.show(
                    context,
                    onSuccess: () {
                      _loadDbProfile();
                      if (mounted) setState(() {});
                    },
                  ),
                ),

              if (isLoggedIn && _deliveryPin != null) ...[
                const SizedBox(height: 14),
                DeliveryPinCard(pin: _deliveryPin!),
              ],

              const SizedBox(height: 16),

              // 2. Quick-Action 3-Card Row (Blinkit / Zepto style)
              Row(
                children: [
                  Expanded(
                    child: _QuickActionCard(
                      icon: Icons.receipt_long_rounded,
                      label: 'Orders',
                      tint: AppColors.primary,
                      onTap: () => _showOrders(context),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _QuickActionCard(
                      icon: Icons.location_on_rounded,
                      label: 'Addresses',
                      tint: const Color(0xFF7C3AED),
                      onTap: () => _openAddresses(context, isLoggedIn),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _QuickActionCard(
                      icon: Icons.headset_mic_rounded,
                      label: 'Support',
                      tint: const Color(0xFF0F766E),
                      onTap: () => _showHelpSupport(context),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 22),

              // 3. Grouped Section: Account & Orders
              const _SectionLabel('ACCOUNT & ORDERS'),
              const SizedBox(height: 8),
              _GroupedCard(
                children: [
                  if (isLoggedIn) ...[
                    _MenuRow(
                      icon: Icons.edit_outlined,
                      iconBg: const Color(0xFFFFF1F2),
                      iconColor: AppColors.primary,
                      title: 'Edit profile',
                      subtitle: 'Update your name',
                      onTap: () => _openEditProfile(
                        context,
                        currentName: displayName,
                        currentPhone: phone,
                        email: email,
                      ),
                    ),
                    const _RowDivider(),
                  ],
                  _MenuRow(
                    icon: Icons.receipt_long_rounded,
                    iconBg: const Color(0xFFFFEEF6),
                    iconColor: AppColors.primary,
                    title: 'Order history & invoices',
                    subtitle: 'Track deliveries & download tax invoices',
                    onTap: () => _showOrders(context),
                  ),
                  const _RowDivider(),
                  _MenuRow(
                    icon: Icons.location_on_outlined,
                    iconBg: const Color(0xFFF3E8FF),
                    iconColor: const Color(0xFF7C3AED),
                    title: 'Saved addresses',
                    subtitle: 'Manage home, work & delivery pins',
                    onTap: () => _openAddresses(context, isLoggedIn),
                  ),
                ],
              ),

              const SizedBox(height: 18),

              // 4. Grouped Section: Support & Heritage
              const _SectionLabel('SUPPORT & INFORMATION'),
              const SizedBox(height: 8),
              _GroupedCard(
                children: [
                  _MenuRow(
                    icon: Icons.headset_mic_outlined,
                    iconBg: const Color(0xFFE6F7F5),
                    iconColor: const Color(0xFF0F766E),
                    title: 'Help & 24×7 support',
                    subtitle: 'Instant melt replacement · +91 73000 51000',
                    onTap: () => _showHelpSupport(context),
                  ),
                  const _RowDivider(),
                  _MenuRow(
                    icon: Icons.icecream_outlined,
                    iconBg: const Color(0xFFFFF4E5),
                    iconColor: const Color(0xFFD97706),
                    title: 'About Sheetal Ice Cream',
                    subtitle: '32+ years of 100% pure dairy heritage',
                    onTap: () => _showAboutSheetal(context),
                  ),
                ],
              ),

              const SizedBox(height: 22),

              // 5. Log Out Button (full-width clean card button)
              if (isLoggedIn) ...[
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      final messenger = ScaffoldMessenger.of(context);
                      await Supabase.instance.client.auth.signOut();
                      if (!mounted) return;
                      setState(() {});
                      messenger.showSnackBar(
                        const SnackBar(
                          content: Text('Logged out successfully'),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    },
                    icon: const Icon(
                      Icons.logout_rounded,
                      size: 18,
                      color: Color(0xFFE53935),
                    ),
                    label: const Text(
                      'Log out',
                      style: TextStyle(
                        color: Color(0xFFE53935),
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      backgroundColor: Colors.white,
                      side: const BorderSide(color: Color(0xFFFFCDD2)),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 22),
              ],

              // 6. Subtle Brand Footer
              Center(
                child: Column(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Image.asset(
                        'assets/images/sheetal_mart_logo.jpeg',
                        height: 36,
                        fit: BoxFit.contain,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Sheetal Ice Cream · 100% Pure Milk',
                      style: TextStyle(
                        fontSize: 11.5,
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
      ),
      ),
    );
  }

  void _openAddresses(BuildContext context, bool isLoggedIn) {
    if (!isLoggedIn) {
      AuthBottomSheet.show(
        context,
        onSuccess: () {
          if (mounted) setState(() {});
        },
      );
    } else {
      SavedAddressesSheet.show(context);
    }
  }

  void _showOrders(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const UserOrdersScreen()),
    );
  }

  void _showHelpSupport(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        ),
        padding: const EdgeInsets.fromLTRB(24, 14, 24, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: Colors.grey.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const Text(
              'Help & Support',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: AppColors.royalPurple,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Need assistance with your Sheetal Ice Cream order? We are here 24×7 with our instant melt replacement guarantee.',
              style: TextStyle(
                fontSize: 13,
                color: AppColors.softMuted,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 14),
            _SupportTile(
              icon: Icons.phone_rounded,
              color: AppColors.primary,
              title: 'Customer Care',
              value: '+91 73000 51000',
              onCopy: () async {
                await Clipboard.setData(
                  const ClipboardData(text: '+91 73000 51000'),
                );
                if (!ctx.mounted) return;
                Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Phone number copied')),
                );
              },
            ),
            const SizedBox(height: 8),
            _SupportTile(
              icon: Icons.email_outlined,
              color: AppColors.royalPurple,
              title: 'Email Support',
              value: 'chatwithus@sheetalfoodworld.com',
              onCopy: () async {
                await Clipboard.setData(
                  const ClipboardData(text: 'chatwithus@sheetalfoodworld.com'),
                );
                if (!ctx.mounted) return;
                Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Support email copied')),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  void _showAboutSheetal(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        ),
        padding: const EdgeInsets.fromLTRB(24, 14, 24, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: Colors.grey.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.asset(
                    'assets/images/sheetal_mart_logo.jpeg',
                    height: 44,
                    width: 44,
                    fit: BoxFit.cover,
                  ),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'About Sheetal Ice Cream',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: AppColors.royalPurple,
                        ),
                      ),
                      Text(
                        'Passion for Perfect Taste',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            const Text(
              'Born from a passion for quality food, Sheetal offers delicious, authentic, and affordable ice creams made from 100% pure milk.\n\n• 32+ Years of Heritage\n• 100+ Exclusive Franchises\n• Pure Dairy Ingredients',
              style: TextStyle(
                fontSize: 13.5,
                color: AppColors.deepInk,
                height: 1.6,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProfileHeroCard extends StatelessWidget {
  const _ProfileHeroCard({
    required this.isLoggedIn,
    required this.displayName,
    required this.email,
    this.phone = '',
    this.onEdit,
    required this.onSignIn,
  });

  final bool isLoggedIn;
  final String displayName;
  final String email;
  final String phone;
  final VoidCallback? onEdit;
  final VoidCallback onSignIn;

  @override
  Widget build(BuildContext context) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        gradient: AppColors.brandGradient,
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.24),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Stack(
        children: [
          // Subtle decorative ice cream watermark on the right
          Positioned(
            right: -14,
            bottom: -14,
            child: Opacity(
              opacity: 0.16,
              child: Image.asset(
                'assets/images/Boll-Top-Cone.png',
                width: 108,
                height: 108,
                fit: BoxFit.contain,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(18),
            child: Row(
              children: [
                // Crisp avatar with white ring
                Container(
                  width: 62,
                  height: 62,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withValues(alpha: 0.22),
                    border: Border.all(color: Colors.white, width: 2.5),
                  ),
                  alignment: Alignment.center,
                  child: isLoggedIn
                      ? Text(
                          displayName.isNotEmpty
                              ? displayName[0].toUpperCase()
                              : 'U',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 26,
                            fontWeight: FontWeight.w900,
                          ),
                        )
                      : const Icon(
                          Icons.person_rounded,
                          color: Colors.white,
                          size: 32,
                        ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (isLoggedIn)
                        Container(
                          margin: const EdgeInsets.only(bottom: 4),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.22),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: const Text(
                            'SHEETAL MEMBER',
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ),
                      Text(
                        isLoggedIn ? displayName : 'Welcome, Guest!',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w900,
                          color: Colors.white,
                        ),
                      ),
                      if (email.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          email,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.white.withValues(alpha: 0.9),
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                      if (isLoggedIn && phone.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          phone.length == 10 ? '+91 $phone' : phone,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.white.withValues(alpha: 0.9),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                      if (!isLoggedIn) ...[
                        const SizedBox(height: 10),
                        ElevatedButton(
                          onPressed: onSignIn,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: AppColors.primary,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 8,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: const Text(
                            'Login with mobile',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (isLoggedIn && onEdit != null)
                  IconButton(
                    tooltip: 'Edit profile',
                    onPressed: onEdit,
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.white.withValues(alpha: 0.22),
                      foregroundColor: Colors.white,
                    ),
                    icon: const Icon(Icons.edit_rounded, size: 18),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _EditProfileSheet extends StatefulWidget {
  const _EditProfileSheet({
    required this.initialName,
    required this.initialPhone,
    required this.email,
  });

  final String initialName;
  final String initialPhone;
  final String email;

  @override
  State<_EditProfileSheet> createState() => _EditProfileSheetState();
}

class _EditProfileSheetState extends State<_EditProfileSheet> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _phoneCtrl;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.initialName);
    _phoneCtrl = TextEditingController(text: widget.initialPhone);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Please enter your full name.');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await SupabaseService.instance.updateUserProfile(
        fullName: name,
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Profile updated successfully'),
          backgroundColor: AppColors.deepInk,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: AppColors.linePink,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Edit Profile',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: AppColors.royalPurple,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: _saving ? null : () => Navigator.of(context).pop(),
                    icon: const Icon(
                      Icons.close_rounded,
                      color: AppColors.softMuted,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _nameCtrl,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(
                  labelText: 'Full Name',
                  prefixIcon: const Icon(
                    Icons.person_outline_rounded,
                    color: AppColors.primary,
                  ),
                  filled: true,
                  fillColor: const Color(0xFFFFF8FC),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: AppColors.linePink),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: AppColors.linePink),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _phoneCtrl,
                readOnly: true,
                decoration: InputDecoration(
                  labelText: 'Mobile number (login)',
                  counterText: '',
                  prefixIcon: const Icon(
                    Icons.phone_outlined,
                    color: AppColors.softMuted,
                  ),
                  filled: true,
                  fillColor: const Color(0xFFF3F4F6),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: AppColors.linePink),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: AppColors.linePink),
                  ),
                ),
              ),
              if (widget.email.isNotEmpty) ...[
              const SizedBox(height: 12),
              TextFormField(
                initialValue: widget.email,
                readOnly: true,
                decoration: InputDecoration(
                  labelText: 'Email',
                  prefixIcon: const Icon(
                    Icons.email_outlined,
                    color: AppColors.softMuted,
                  ),
                  filled: true,
                  fillColor: const Color(0xFFF3F4F6),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: Color(0xFFE5E7EB)),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: Color(0xFFE5E7EB)),
                  ),
                ),
              ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(
                  _error!,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFFB91C1C),
                  ),
                ),
              ],
              const SizedBox(height: 18),
              SizedBox(
                height: 48,
                child: FilledButton(
                  onPressed: _saving ? null : _save,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: _saving
                      ? const IceCreamLoader.small(size: 24)
                      : const Text(
                          'Save Changes',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QuickActionCard extends StatelessWidget {
  const _QuickActionCard({
    required this.icon,
    required this.label,
    required this.tint,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color tint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: AppColors.borderPink.withValues(alpha: 0.7)),
      ),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
          child: Column(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: tint.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, color: tint, size: 20),
              ),
              const SizedBox(height: 7),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: AppColors.deepInk,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w800,
          color: AppColors.softMuted,
          letterSpacing: 0.8,
        ),
      ),
    );
  }
}

class _GroupedCard extends StatelessWidget {
  const _GroupedCard({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.borderPink.withValues(alpha: 0.7)),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(children: children),
    );
  }
}

class _RowDivider extends StatelessWidget {
  const _RowDivider();

  @override
  Widget build(BuildContext context) {
    return const Divider(
      height: 1,
      indent: 66,
      endIndent: 16,
      color: AppColors.linePink,
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({
    required this.icon,
    required this.iconBg,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final Color iconBg;
  final Color iconColor;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: ListTile(
        onTap: onTap,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        leading: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: iconBg,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, color: iconColor, size: 20),
        ),
        title: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: AppColors.deepInk,
          ),
        ),
        subtitle: Text(
          subtitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 11.5,
            color: AppColors.softMuted,
          ),
        ),
        trailing: const Icon(
          Icons.chevron_right_rounded,
          size: 20,
          color: Colors.black26,
        ),
      ),
    );
  }
}

class _SupportTile extends StatelessWidget {
  const _SupportTile({
    required this.icon,
    required this.color,
    required this.title,
    required this.value,
    required this.onCopy,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String value;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFFFFF8FC),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.borderPink),
      ),
      child: ListTile(
        leading: Icon(icon, color: color),
        title: Text(
          title,
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
        ),
        subtitle: Text(value, style: const TextStyle(fontSize: 12.5)),
        trailing: IconButton(
          tooltip: 'Copy',
          onPressed: onCopy,
          icon: Icon(Icons.copy_rounded, size: 18, color: color),
        ),
      ),
    );
  }
}
