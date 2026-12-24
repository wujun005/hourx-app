import 'dart:async';

import 'package:country_picker/country_picker.dart';
import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:hourx_app/core/format/input_digits.dart';
import 'package:hourx_app/core/storage/key_value_store.dart';
import 'package:phone_numbers_parser/metadata.dart' show metadataByIsoCode;
import 'package:phone_numbers_parser/phone_numbers_parser.dart';

const _regionKey = 'auth.phoneRegion';
const defaultAuthPhoneRegion = IsoCode.AE;

final authPhoneCountries = {
  for (final country in CountryService().getAll())
    if (isoCodeConversionMap[country.countryCode] case final IsoCode code)
      if (metadataByIsoCode.containsKey(code)) code: country,
};

String authCallingCode(IsoCode region) =>
    '+${metadataByIsoCode[region]!.countryCode}';

String authPhoneHint(IsoCode region) {
  final example = authPhoneCountries[region]?.example ?? '';
  return region == defaultAuthPhoneRegion || example.isEmpty
      ? 'reg.phoneHint'.tr
      : example;
}

IsoCode authPhoneRegion() {
  final store = Get.isRegistered<KeyValueStore>()
      ? Get.find<KeyValueStore>()
      : null;
  final region = isoCodeConversionMap[store?.readString(_regionKey)];
  return authPhoneCountries.containsKey(region)
      ? region!
      : defaultAuthPhoneRegion;
}

void rememberAuthPhoneRegion(IsoCode region) {
  if (Get.isRegistered<KeyValueStore>()) {
    unawaited(
      Get.find<KeyValueStore>()
          .writeString(_regionKey, region.name)
          .catchError((Object _) {}),
    );
  }
}

final _phoneCharacters = RegExp(r'^\+?[\d\s()-]+$');
final _internationalPhone = RegExp(r'^\+[1-9]\d{7,14}$');

String? resolveAuthPhone(String input, IsoCode region) {
  final value = normalizeDigits(input).trim();
  if (!_phoneCharacters.hasMatch(value)) return null;
  String? international;
  try {
    international = PhoneNumber.parse(
      value,
      callerCountry: region,
    ).international;
  } on PhoneNumberException {
    international = value.startsWith('+')
        ? value.replaceAll(RegExp(r'[^+\d]'), '')
        : null;
  }
  return international != null && _internationalPhone.hasMatch(international)
      ? international
      : null;
}

/// Splits a complete pasted international number into its picker and local field.
({IsoCode region, String national})? splitAuthPhone(String input) {
  final value = normalizeDigits(input).trim();
  if (!value.startsWith('+') || !_phoneCharacters.hasMatch(value)) return null;
  try {
    final phone = PhoneNumber.parse(value);
    if (!authPhoneCountries.containsKey(phone.isoCode) ||
        !phone.isValidLength()) {
      return null;
    }
    return (
      region: phone.isoCode,
      national: phone.format(format: PhoneNumberFormat.nsn),
    );
  } on PhoneNumberException {
    return null;
  }
}

({IsoCode region, String national})? splitAuthPhoneEdit(
  String previous,
  String value,
) {
  // Leave incremental input alone while recognizing paste, autofill and replacement.
  if (value.startsWith(previous) && value.length == previous.length + 1) {
    return null;
  }
  return splitAuthPhone(value);
}

void replaceAuthPhoneText(TextEditingController controller, String text) {
  controller.value = TextEditingValue(
    text: text,
    selection: TextSelection.collapsed(offset: text.length),
  );
}
