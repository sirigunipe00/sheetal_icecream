import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sheetal_icecream/core/theme/app_colors.dart';
import 'package:sheetal_icecream/core/widgets/ice_cream_loader.dart';
import 'package:sheetal_icecream/data/admin/warehouse_reports_repository.dart';
import 'package:sheetal_icecream/data/models/warehouse.dart';

class WarehousesScreen extends StatefulWidget {
  const WarehousesScreen({super.key});

  @override
  State<WarehousesScreen> createState() => _WarehousesScreenState();
}

class _WarehousesScreenState extends State<WarehousesScreen> {
  final _repo = WarehouseReportsRepository.instance;
  List<Warehouse> _warehouses = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await _repo.fetchWarehouses();
      if (!mounted) return;
      setState(() {
        _warehouses = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  String _nextArlCode() {
    var maxNum = 0;
    final regex = RegExp(r'^ARL-(\d+)$', caseSensitive: false);
    for (final w in _warehouses) {
      final m = regex.firstMatch(w.code.trim());
      if (m != null) {
        final n = int.tryParse(m.group(1)!) ?? 0;
        if (n > maxNum) maxNum = n;
      }
    }
    return 'ARL-${maxNum + 1}';
  }

  Future<void> _openEditor([Warehouse? existing]) async {
    final result = await showModalBottomSheet<_StoreSaveResult>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _WarehouseEditorSheet(
        existing: existing,
        suggestedCode: existing == null ? _nextArlCode() : null,
      ),
    );
    if (result != null) {
      await _load();
      if (result.credentials != null && mounted) {
        await _showCredentialsDialog(result.credentials!);
      }
    }
  }

  Future<void> _showCredentialsDialog(_StoreCredentials creds) async {
    final shareText = 'Sheetal Store App Login\n'
        'Store: ${creds.storeName} (${creds.storeCode})\n'
        'Email: ${creds.email}\n'
        'Password: ${creds.password}';
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Row(
          children: [
            Icon(Icons.verified_user_rounded, color: AppColors.primary),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Store Login Ready',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Share these credentials with the store staff so they can sign in on the Sheetal Store app:',
              style: TextStyle(fontSize: 13, color: AppColors.softMuted),
            ),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFFFF4FA),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.borderPink),
              ),
              child: SelectableText(
                shareText,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.deepInk,
                  height: 1.5,
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Done'),
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: AppColors.primary),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: shareText));
              if (!ctx.mounted) return;
              ScaffoldMessenger.of(ctx).showSnackBar(
                const SnackBar(content: Text('Store login credentials copied')),
              );
            },
            icon: const Icon(Icons.copy_rounded, size: 17),
            label: const Text('Copy Credentials'),
          ),
        ],
      ),
    );
  }

  Future<void> _toggleActive(Warehouse w, bool value) async {
    try {
      await _repo.toggleWarehouseActive(w.id, value);
      _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not update store: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final activeCount = _warehouses.where((w) => w.isActive).length;

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: const Text(
          'Warehouses & Stores',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w800,
            color: AppColors.royalPurple,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _load,
            icon: const Icon(Icons.refresh_rounded, color: AppColors.primary),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openEditor(),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add_business_rounded),
        label: const Text(
          'Add Store',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        color: AppColors.primary,
        child: _loading
            ? const Center(
                child: IceCreamLoader(label: 'Loading stores…'),
              )
            : _error != null
                ? ListView(
                    padding: const EdgeInsets.all(24),
                    children: [
                      Text(
                        'Could not load warehouses:\n$_error',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: AppColors.softMuted),
                      ),
                      const SizedBox(height: 12),
                      Center(
                        child: FilledButton(
                          onPressed: _load,
                          child: const Text('Retry'),
                        ),
                      ),
                    ],
                  )
                : ListView(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
                    children: [
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: AppColors.borderPink),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.hub_rounded,
                              color: AppColors.primary,
                              size: 28,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${_warehouses.length} Store${_warehouses.length == 1 ? '' : 's'} · $activeCount Active',
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w800,
                                      color: AppColors.deepInk,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  const Text(
                                    'New orders auto-route to the nearest active store with stock.',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: AppColors.softMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      for (final w in _warehouses)
                        _WarehouseCard(
                          warehouse: w,
                          onEdit: () => _openEditor(w),
                          onToggleActive: (v) => _toggleActive(w, v),
                        ),
                    ],
                  ),
      ),
    );
  }
}

class _WarehouseCard extends StatelessWidget {
  const _WarehouseCard({
    required this.warehouse,
    required this.onEdit,
    required this.onToggleActive,
  });

  final Warehouse warehouse;
  final VoidCallback onEdit;
  final ValueChanged<bool> onToggleActive;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: warehouse.isCentral
              ? AppColors.primary.withValues(alpha: 0.45)
              : AppColors.borderPink,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            warehouse.name,
                            style: const TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w800,
                              color: AppColors.deepInk,
                            ),
                          ),
                        ),
                        if (warehouse.isCentral) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.primary.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: const Text(
                              'CENTRAL',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: AppColors.primary,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${warehouse.code} · Radius ${warehouse.serviceRadiusKm.toStringAsFixed(0)} km',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.softMuted,
                      ),
                    ),
                  ],
                ),
              ),
              Switch(
                value: warehouse.isActive,
                activeThumbColor: AppColors.primary,
                onChanged: onToggleActive,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '${warehouse.address}${warehouse.pincode != null && warehouse.pincode!.isNotEmpty ? ' - ${warehouse.pincode}' : ''}',
            style: const TextStyle(
              fontSize: 12.5,
              color: AppColors.deepInk,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              Text(
                'Phone: ${warehouse.phone}',
                style: const TextStyle(fontSize: 11.5, color: AppColors.softMuted),
              ),
              if (warehouse.email != null && warehouse.email!.isNotEmpty)
                Text(
                  'Login: ${warehouse.email}',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.royalPurple,
                  ),
                ),
              if (warehouse.gstin != null && warehouse.gstin!.isNotEmpty)
                Text(
                  'GSTIN: ${warehouse.gstin}',
                  style: const TextStyle(fontSize: 11.5, color: AppColors.softMuted),
                ),
              if (warehouse.latitude != null && warehouse.longitude != null)
                Text(
                  'GPS: ${warehouse.latitude!.toStringAsFixed(4)}, ${warehouse.longitude!.toStringAsFixed(4)}',
                  style: const TextStyle(fontSize: 11.5, color: AppColors.softMuted),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerRight,
            child: OutlinedButton.icon(
              onPressed: onEdit,
              icon: const Icon(Icons.edit_outlined, size: 16),
              label: const Text('Edit Store'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.primary,
                side: const BorderSide(color: AppColors.borderPink),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StoreCredentials {
  const _StoreCredentials({
    required this.storeName,
    required this.storeCode,
    required this.email,
    required this.password,
  });

  final String storeName;
  final String storeCode;
  final String email;
  final String password;
}

class _StoreSaveResult {
  const _StoreSaveResult({this.credentials});
  final _StoreCredentials? credentials;
}

class _WarehouseEditorSheet extends StatefulWidget {
  const _WarehouseEditorSheet({this.existing, this.suggestedCode});

  final Warehouse? existing;
  final String? suggestedCode;

  @override
  State<_WarehouseEditorSheet> createState() => _WarehouseEditorSheetState();
}

class _WarehouseEditorSheetState extends State<_WarehouseEditorSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _code;
  late final TextEditingController _name;
  late final TextEditingController _phone;
  late final TextEditingController _address;
  late final TextEditingController _city;
  late final TextEditingController _pincode;
  late final TextEditingController _lat;
  late final TextEditingController _lng;
  late final TextEditingController _radius;
  late final TextEditingController _gstin;
  late final TextEditingController _loginEmail;
  late final TextEditingController _loginPassword;
  late final TextEditingController _staffName;
  bool _hidePassword = true;
  bool _isActive = true;
  bool _isCentral = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final w = widget.existing;
    _code = TextEditingController(text: w?.code ?? widget.suggestedCode ?? '');
    _name = TextEditingController(text: w?.name ?? '');
    _phone = TextEditingController(text: w?.phone ?? '+91 73000 51000');
    _address = TextEditingController(text: w?.address ?? '');
    _city = TextEditingController(text: w?.city ?? '');
    _pincode = TextEditingController(text: w?.pincode ?? '');
    _lat = TextEditingController(
      text: w?.latitude?.toString() ?? '',
    );
    _lng = TextEditingController(
      text: w?.longitude?.toString() ?? '',
    );
    _radius = TextEditingController(
      text: (w?.serviceRadiusKm ?? 12).toStringAsFixed(0),
    );
    _gstin = TextEditingController(text: w?.gstin ?? '36AABCS1429B1ZB');
    _loginEmail = TextEditingController(text: w?.email ?? '');
    _loginPassword = TextEditingController();
    _staffName = TextEditingController();
    _isActive = w?.isActive ?? true;
    _isCentral = w?.isCentral ?? false;
  }

  @override
  void dispose() {
    _code.dispose();
    _name.dispose();
    _phone.dispose();
    _address.dispose();
    _city.dispose();
    _pincode.dispose();
    _lat.dispose();
    _lng.dispose();
    _radius.dispose();
    _gstin.dispose();
    _loginEmail.dispose();
    _loginPassword.dispose();
    _staffName.dispose();
    super.dispose();
  }

  void _generatePassword() {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghjkmnpqrstuvwxyz23456789';
    final rand = Random.secure();
    final pass = List.generate(10, (_) => chars[rand.nextInt(chars.length)]).join();
    setState(() {
      _loginPassword.text = pass;
      _hidePassword = false;
    });
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final loginEmail = _loginEmail.text.trim();
      final loginPassword = _loginPassword.text;
      final model = Warehouse(
        id: widget.existing?.id ?? '',
        code: _code.text,
        name: _name.text,
        phone: _phone.text,
        email: loginEmail.isEmpty ? widget.existing?.email : loginEmail,
        address: _address.text,
        city: _city.text,
        pincode: _pincode.text,
        latitude: double.tryParse(_lat.text.trim()),
        longitude: double.tryParse(_lng.text.trim()),
        serviceRadiusKm: double.tryParse(_radius.text.trim()) ?? 12,
        gstin: _gstin.text,
        isActive: _isActive,
        isCentral: _isCentral,
      );
      final saved = await WarehouseReportsRepository.instance.upsertWarehouse(
        model,
        isNew: widget.existing == null,
      );

      _StoreCredentials? creds;
      if (loginEmail.isNotEmpty && loginPassword.isNotEmpty) {
        final staff = _staffName.text.trim().isEmpty
            ? saved.name
            : _staffName.text.trim();
        await WarehouseReportsRepository.instance.provisionStoreLogin(
          warehouseId: saved.id,
          email: loginEmail,
          password: loginPassword,
          fullName: staff,
          phone: saved.phone,
        );
        creds = _StoreCredentials(
          storeName: saved.name,
          storeCode: saved.code,
          email: loginEmail,
          password: loginPassword,
        );
      }

      if (!mounted) return;
      Navigator.pop(context, _StoreSaveResult(credentials: creds));
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to save store: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + bottom),
      child: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.existing == null ? 'Add New Warehouse / Store' : 'Edit Store',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: AppColors.royalPurple,
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: TextFormField(
                      controller: _code,
                      decoration: const InputDecoration(
                        labelText: 'Store Code*',
                        hintText: 'HYD-WEST',
                      ),
                      validator: (v) =>
                          (v == null || v.trim().isEmpty) ? 'Required' : null,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 3,
                    child: TextFormField(
                      controller: _name,
                      decoration: const InputDecoration(
                        labelText: 'Store Name*',
                        hintText: 'Sheetal Jubilee Hills',
                      ),
                      validator: (v) =>
                          (v == null || v.trim().isEmpty) ? 'Required' : null,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _address,
                decoration: const InputDecoration(labelText: 'Full Address*'),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Required' : null,
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _city,
                      decoration: const InputDecoration(labelText: 'City'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextFormField(
                      controller: _pincode,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Pincode'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _phone,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(labelText: 'Phone'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextFormField(
                      controller: _radius,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Radius (km)'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _lat,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                        signed: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Latitude',
                        hintText: 'e.g. 16.5062',
                      ),
                      validator: (v) {
                        final t = v?.trim() ?? '';
                        if (t.isEmpty) return null;
                        final d = double.tryParse(t);
                        if (d == null || d < -90 || d > 90) {
                          return 'Invalid latitude';
                        }
                        return null;
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextFormField(
                      controller: _lng,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                        signed: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Longitude',
                        hintText: 'e.g. 80.6480',
                      ),
                      validator: (v) {
                        final t = v?.trim() ?? '';
                        if (t.isEmpty) return null;
                        final d = double.tryParse(t);
                        if (d == null || d < -180 || d > 180) {
                          return 'Invalid longitude';
                        }
                        return null;
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _gstin,
                decoration: const InputDecoration(labelText: 'GSTIN (for invoices)'),
              ),
              const SizedBox(height: 16),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF4FA),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.borderPink),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.key_rounded, color: AppColors.primary, size: 18),
                        const SizedBox(width: 6),
                        Text(
                          widget.existing == null
                              ? 'Store App Login Credentials'
                              : 'Set / Reset Store App Login',
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            color: AppColors.royalPurple,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      widget.existing == null
                          ? 'Create the email & password to hand to store staff.'
                          : 'Leave password blank to keep the existing login.',
                      style: const TextStyle(fontSize: 12, color: AppColors.softMuted),
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: _staffName,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(
                        labelText: 'Manager / Staff Name (optional)',
                        hintText: 'Defaults to store name',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: _loginEmail,
                      keyboardType: TextInputType.emailAddress,
                      autocorrect: false,
                      decoration: InputDecoration(
                        labelText: widget.existing == null
                            ? 'Store Login Email*'
                            : 'Store Login Email',
                        hintText: 'store.arl1@sheetal.app',
                      ),
                      validator: (v) {
                        final email = (v ?? '').trim();
                        final pass = _loginPassword.text;
                        if (widget.existing == null && email.isEmpty) {
                          return 'Login email is required';
                        }
                        if (pass.isNotEmpty && email.isEmpty) {
                          return 'Enter login email';
                        }
                        if (email.isNotEmpty && !email.contains('@')) {
                          return 'Enter a valid email';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 10),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _loginPassword,
                            obscureText: _hidePassword,
                            decoration: InputDecoration(
                              labelText: widget.existing == null
                                  ? 'Store Login Password*'
                                  : 'New Password (optional)',
                              suffixIcon: IconButton(
                                onPressed: () => setState(() => _hidePassword = !_hidePassword),
                                icon: Icon(
                                  _hidePassword
                                      ? Icons.visibility_outlined
                                      : Icons.visibility_off_outlined,
                                ),
                              ),
                            ),
                            validator: (v) {
                              final pass = v ?? '';
                              if (widget.existing == null && pass.length < 6) {
                                return 'Min 6 characters';
                              }
                              if (pass.isNotEmpty && pass.length < 6) {
                                return 'Min 6 characters';
                              }
                              return null;
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: OutlinedButton(
                            onPressed: _generatePassword,
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppColors.primary,
                              side: const BorderSide(color: AppColors.borderPink),
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
                            ),
                            child: const Text('Generate'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Active (accepting orders)'),
                value: _isActive,
                activeThumbColor: AppColors.primary,
                onChanged: (v) => setState(() => _isActive = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Central / Fallback Warehouse'),
                value: _isCentral,
                activeThumbColor: AppColors.primary,
                onChanged: (v) => setState(() => _isCentral = v),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: FilledButton(
                  onPressed: _saving ? null : _save,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primary,
                  ),
                  child: _saving
                      ? const IceCreamLoader.small(size: 24)
                      : const Text(
                          'Save Warehouse',
                          style: TextStyle(fontWeight: FontWeight.w800),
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
