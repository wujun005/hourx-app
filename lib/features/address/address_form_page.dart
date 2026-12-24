import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/format/input_digits.dart';
import 'package:hourx_app/core/ui/app_feedback.dart';
import 'package:hourx_app/features/address/address_book.dart';
import 'package:hourx_app/features/address/google_address_map.dart';
import 'package:hourx_app/features/auth/auth_service.dart';

class AddressFormPage extends StatefulWidget {
  const AddressFormPage({super.key});

  @override
  State<AddressFormPage> createState() => _AddressFormPageState();
}

class _AddressFormPageState extends State<AddressFormPage> {
  static const _dials = ['+971', '+966', '+1', '+44', '+91', '+86'];

  late final SavedAddress? _existing;
  late final bool _fromMap;
  late final int _authRevision;
  final _community = TextEditingController();
  final _street = TextEditingController();
  final _building = TextEditingController();
  final _unit = TextEditingController();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _notes = TextEditingController();
  final _entry = TextEditingController();
  final _parking = TextEditingController();
  final _pinFields = <TextEditingController, String>{};
  var _dial = '+971';
  var _label = 'home';
  var _noUnit = false;
  var _reviewPin = false;
  var _confirmedPin = false;
  var _busy = false;
  String? _error;
  String? _pinLabel;
  double? _lat;
  double? _lng;

  @override
  void initState() {
    super.initState();
    _authRevision = Get.find<AuthController>().revision;
    final args = Get.arguments;
    _existing = args is SavedAddress ? args : null;
    _fromMap = args is String;
    final current = _existing;
    if (current != null) {
      _community.text = current.community;
      _street.text = current.line;
      _building.text = current.building;
      _unit.text = current.unit;
      _name.text = current.contactName;
      _phone.text = current.phone;
      _notes.text = current.access;
      _dial = _dials.contains(current.dialCode) ? current.dialCode : '+971';
      _label = current.category;
      _noUnit = current.unit.trim().isEmpty;
      _lat = current.latitude;
      _lng = current.longitude;
    } else if (args is String) {
      final place = _placeFor(args);
      _community.text = place.titleKey.tr;
      _street.text = place.subtitleKey.tr;
      _pinFields[_community] = _community.text;
      _pinFields[_street] = _street.text;
    }
  }

  MapPlace _placeFor(String id) {
    for (final place in mapPlaces) {
      if (place.id == id) return place;
    }
    return Get.find<AddressBook>().pin;
  }

  @override
  void dispose() {
    _community.dispose();
    _street.dispose();
    _building.dispose();
    _unit.dispose();
    _name.dispose();
    _phone.dispose();
    _notes.dispose();
    _entry.dispose();
    _parking.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy || !mounted) return;
    if (_authRevision != Get.find<AuthController>().revision) {
      setState(() => _error = 'auth.failed'.tr);
      return;
    }
    final community = _community.text.trim();
    final street = _street.text.trim();
    final building = _building.text.trim();
    final unit = _noUnit ? '' : _unit.text.trim();
    final name = _name.text.trim();
    final phone = normalizeDigits(_phone.text.trim());
    if (community.length < 2) {
      setState(() => _error = 'addr.needCommunity'.tr);
      return;
    }
    if (street.length < 2) {
      setState(() => _error = 'addr.needStreet'.tr);
      return;
    }
    if (building.isEmpty) {
      setState(() => _error = 'addr.needBuilding'.tr);
      return;
    }
    if (!_noUnit && unit.isEmpty) {
      setState(() => _error = 'addr.needUnit'.tr);
      return;
    }
    if (_reviewPin && !_confirmedPin) {
      setState(() => _error = 'addr.confirmPinRequired'.tr);
      return;
    }
    if (name.isEmpty) {
      setState(() => _error = 'addr.needName'.tr);
      return;
    }
    if (!isValidPhoneInput(phone)) {
      setState(() => _error = 'addr.needPhone'.tr);
      return;
    }
    final names = _split(name);
    final book = Get.find<AddressBook>();
    final address = SavedAddress(
      id: _existing?.id ?? DateTime.now().millisecondsSinceEpoch.toString(),
      label: _label,
      title: building,
      line: street,
      building: building,
      unit: unit,
      firstName: names.$1,
      lastName: names.$2,
      phone: phone,
      access: [
        _notes.text.trim(),
        if (_entry.text.trim().isNotEmpty)
          '${'addr.entry'.tr}: ${_entry.text.trim()}',
        if (_parking.text.trim().isNotEmpty)
          '${'addr.parking'.tr}: ${_parking.text.trim()}',
      ].where((value) => value.isNotEmpty).join('\n'),
      placeId: _existing?.placeId ?? book.pin.id,
      community: community,
      dialCode: _dial,
      latitude: _lat,
      longitude: _lng,
    );
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_existing != null) {
        await book.saveChanges(address);
      } else {
        await book.create(address);
      }
      if (!mounted) return;
      showToast(_existing == null ? 'addr.savedToast'.tr : 'addr.updated'.tr);
      Get.back(result: true);
      if (_fromMap) Get.back();
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'addr.saveFailed'.tr);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final editing = _existing != null;
    final language = Get.locale?.languageCode ?? 'en';
    return Scaffold(
      backgroundColor: AppColors.canvas,
      resizeToAvoidBottomInset: false,
      body: SafeArea(
        child: Column(
          children: [
            Material(
              color: Colors.white,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 62),
                child: Row(
                  children: [
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            'HOURX HOME',
                            style: AppText.label.copyWith(
                              fontSize: 9,
                              letterSpacing: 1.7,
                              color: AppColors.mist,
                            ),
                          ),
                          Text(
                            editing ? 'addr.editTitle'.tr : 'addr.addTitle'.tr,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.label.copyWith(fontSize: 17),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: _busy ? null : Get.back,
                      icon: const Icon(Icons.close),
                    ),
                    const SizedBox(width: 4),
                  ],
                ),
              ),
            ),
            Expanded(
              child: Stack(
                children: [
                  Positioned.fill(
                    child: GoogleAddressMap(
                      languageCode: language,
                      latitude: _existing?.latitude,
                      longitude: _existing?.longitude,
                      onSelect: _applyPin,
                    ),
                  ),
                  DraggableScrollableSheet(
                    initialChildSize: 0.34,
                    minChildSize: 0.16,
                    maxChildSize: 0.92,
                    builder: (context, scroll) {
                      return Material(
                        color: Colors.white,
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(20),
                        ),
                        child: ListView(
                          controller: scroll,
                          padding: EdgeInsets.fromLTRB(
                            16,
                            8,
                            16,
                            24 + MediaQuery.viewInsetsOf(context).bottom,
                          ),
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          children: [
                            Center(
                              child: Container(
                                width: 42,
                                height: 4,
                                margin: const EdgeInsets.only(bottom: 10),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFD6DEE8),
                                  borderRadius: BorderRadius.circular(99),
                                ),
                              ),
                            ),
                            DecoratedBox(
                              decoration: BoxDecoration(
                                color: AppColors.canvas,
                                border: Border.all(color: AppColors.line),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(10),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'addr.completeTitle'.tr,
                                      style: AppText.label.copyWith(
                                        fontSize: 14,
                                      ),
                                    ),
                                    Text(
                                      'addr.completeHint'.tr,
                                      style: AppText.body.copyWith(
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            if (_pinLabel != null) ...[
                              const SizedBox(height: 6),
                              Text(
                                _pinLabel!,
                                style: const TextStyle(
                                  color: Color(0xFF047857),
                                  fontSize: 12,
                                ),
                              ),
                            ],
                            const SizedBox(height: 14),
                            Text(
                              'addr.type'.tr,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 8),
                            IntrinsicHeight(
                              child: Row(
                                spacing: 8,
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  for (final item in const [
                                    'home',
                                    'office',
                                    'other',
                                  ])
                                    Expanded(
                                      child: _TypeChip(
                                        label: 'addr.$item'.tr,
                                        icon: item == 'office'
                                            ? Icons.apartment_outlined
                                            : item == 'other'
                                            ? Icons.place_outlined
                                            : Icons.home_outlined,
                                        selected: _label == item,
                                        onTap: () =>
                                            setState(() => _label = item),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 18),
                            _Section(
                              icon: Icons.location_on_outlined,
                              title: 'addr.addressDetails'.tr,
                              body: 'addr.dubaiHint'.tr,
                            ),
                            _Field(
                              controller: _community,
                              label: 'addr.community'.tr,
                              hint: 'addr.communityHint'.tr,
                            ),
                            _Field(
                              controller: _street,
                              label: 'addr.street'.tr,
                              hint: 'addr.streetHint'.tr,
                            ),
                            _Field(
                              controller: _building,
                              label: 'addr.buildingVilla'.tr,
                              hint: 'addr.buildingHint'.tr,
                            ),
                            CheckboxListTile(
                              contentPadding: EdgeInsets.zero,
                              controlAffinity: ListTileControlAffinity.leading,
                              title: Text('addr.noUnit'.tr),
                              value: _noUnit,
                              onChanged: _busy
                                  ? null
                                  : (value) =>
                                        setState(() => _noUnit = value == true),
                            ),
                            if (!_noUnit)
                              _Field(
                                controller: _unit,
                                label: 'addr.unitFloor'.tr,
                                hint: 'addr.unitHint'.tr,
                              ),
                            if (_reviewPin)
                              CheckboxListTile(
                                contentPadding: EdgeInsets.zero,
                                controlAffinity:
                                    ListTileControlAffinity.leading,
                                title: Text('addr.confirmPin'.tr),
                                value: _confirmedPin,
                                onChanged: _busy
                                    ? null
                                    : (value) => setState(() {
                                        _confirmedPin = value == true;
                                        if (_confirmedPin &&
                                            _error ==
                                                'addr.confirmPinRequired'.tr) {
                                          _error = null;
                                        }
                                      }),
                              ),
                            const SizedBox(height: 8),
                            _Section(
                              icon: Icons.person_outline,
                              title: 'addr.contact'.tr,
                              body: 'addr.contactHint'.tr,
                            ),
                            _Field(
                              controller: _name,
                              label: 'addr.fullName'.tr,
                              hint: 'addr.nameHint'.tr,
                            ),
                            Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: Text(
                                'addr.phone'.tr,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            IntrinsicHeight(
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: const Color(0xFFE2E8F0),
                                      ),
                                    ),
                                    child: DropdownButtonHideUnderline(
                                      child: DropdownButton<String>(
                                        value: _dial,
                                        items: [
                                          for (final code in _dials)
                                            DropdownMenuItem(
                                              value: code,
                                              child: Text(
                                                code,
                                                textDirection:
                                                    TextDirection.ltr,
                                              ),
                                            ),
                                        ],
                                        onChanged: (value) {
                                          if (value != null) {
                                            setState(() => _dial = value);
                                          }
                                        },
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: TextField(
                                      controller: _phone,
                                      textDirection: TextDirection.ltr,
                                      keyboardType: TextInputType.phone,
                                      decoration:
                                          _decoration('addr.phoneHint'.tr)
                                              .copyWith(
                                                hintTextDirection:
                                                    TextDirection.ltr,
                                              ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 16),
                            _Section(
                              icon: Icons.notes_outlined,
                              title: 'addr.notes'.tr,
                              body: '',
                            ),
                            TextField(
                              controller: _notes,
                              minLines: 2,
                              maxLines: 4,
                              decoration: _decoration('addr.notesHint'.tr),
                            ),
                            const SizedBox(height: 12),
                            TextField(
                              controller: _entry,
                              maxLines: 2,
                              minLines: 1,
                              decoration: _decoration('addr.entryHint'.tr)
                                  .copyWith(labelText: 'addr.entry'.tr),
                            ),
                            const SizedBox(height: 12),
                            TextField(
                              controller: _parking,
                              maxLines: 2,
                              minLines: 1,
                              decoration: _decoration('addr.parkingHint'.tr)
                                  .copyWith(labelText: 'addr.parking'.tr),
                            ),
                            if (_error != null) ...[
                              const SizedBox(height: 12),
                              Text(
                                _error!,
                                style: const TextStyle(
                                  color: Color(0xFFB91C1C),
                                ),
                              ),
                            ],
                            const SizedBox(height: 16),
                            SizedBox(
                              width: double.infinity,
                              child: FilledButton(
                                onPressed: _busy ? null : _save,
                                style: FilledButton.styleFrom(
                                  backgroundColor: const Color(0xFF05152B),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                                child: Text(
                                  _busy
                                      ? 'addr.saving'.tr
                                      : (editing
                                            ? 'addr.saveChanges'.tr
                                            : 'addr.save'.tr),
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _applyPin(MapAddressPick pick) {
    if (!mounted || _busy) return;
    final moved = _lat != pick.latitude || _lng != pick.longitude;
    var retainedDetail = !_noUnit && _unit.text.trim().isNotEmpty;
    for (final (field, value) in [
      (_community, pick.community),
      (_street, pick.street),
      (_building, pick.building),
    ]) {
      final previous = field.text.trim();
      final next = value.trim();
      if (!pick.addressResolved) {
        retainedDetail = retainedDetail || previous.isNotEmpty;
        continue;
      }
      if (previous.isEmpty || previous == _pinFields[field]) {
        if (moved || next.isNotEmpty) {
          field.text = next;
          _pinFields[field] = next;
        }
      } else if (previous != next) {
        retainedDetail = true;
      }
    }
    setState(() {
      _lat = pick.latitude;
      _lng = pick.longitude;
      _pinLabel = pick.formatted;
      if (moved) {
        _reviewPin = retainedDetail;
        _confirmedPin = false;
      }
    });
  }
}

(String, String) _split(String full) {
  final parts = full
      .trim()
      .split(RegExp(r'\s+'))
      .where((part) => part.isNotEmpty)
      .toList();
  if (parts.length < 2) return (full.trim(), '');
  return (parts.first, parts.sublist(1).join(' '));
}

InputDecoration _decoration(String hint) {
  return InputDecoration(
    hintText: hint,
    filled: true,
    fillColor: Colors.white,
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
    ),
  );
}

class _Field extends StatelessWidget {
  const _Field({
    required this.controller,
    required this.label,
    required this.hint,
  });

  final TextEditingController controller;
  final String label;
  final String hint;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          TextField(controller: controller, decoration: _decoration(hint)),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.icon, required this.title, required this.body});

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Icon(icon, color: const Color(0xFF05152B)),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                if (body.isNotEmpty)
                  Text(
                    body,
                    style: const TextStyle(
                      color: Color(0xFF64748B),
                      fontSize: 12,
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

class _TypeChip extends StatelessWidget {
  const _TypeChip({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? const Color(0xFF05152B) : Colors.white,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Column(
            children: [
              Icon(
                icon,
                size: 18,
                color: selected ? Colors.white : const Color(0xFF05152B),
              ),
              const SizedBox(height: 4),
              Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: selected ? Colors.white : const Color(0xFF05152B),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
