import 'package:country_picker/country_picker.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/core/format/input_digits.dart';
import 'package:hourx_app/features/auth/auth_phone.dart';
import 'package:phone_numbers_parser/phone_numbers_parser.dart';

class AuthPhoneRegionPicker extends StatelessWidget {
  const AuthPhoneRegionPicker({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final IsoCode value;
  final ValueChanged<IsoCode>? onChanged;

  @override
  Widget build(BuildContext context) {
    final country = authPhoneCountries[value]!;
    final name =
        CountryLocalizations(Localizations.localeOf(context))
            .countryName(countryCode: value.name) ??
        country.name;
    final code = authCallingCode(value);
    return TextButton(
      style: TextButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        minimumSize: const Size(0, 44),
        foregroundColor: AppColors.ink,
        backgroundColor: AppColors.sandSoft,
        textStyle: AppText.label.copyWith(fontSize: 13),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
      ),
      onPressed: onChanged == null
          ? null
          : () async {
              final selected = await showModalBottomSheet<IsoCode>(
                context: context,
                isScrollControlled: true,
                useSafeArea: true,
                builder: (_) => _CountrySheet(selected: value),
              );
              if (context.mounted && selected != null) {
                onChanged?.call(selected);
              }
            },
      child: Semantics(
        label: '${'auth.phoneRegion'.tr}, $name $code',
        excludeSemantics: true,
        child: Row(
          textDirection: TextDirection.ltr,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(country.flagEmoji),
            const SizedBox(width: 5),
            Text(code, textDirection: TextDirection.ltr),
            const Icon(Icons.expand_more_rounded, size: 16),
          ],
        ),
      ),
    );
  }
}

class _CountrySheet extends StatefulWidget {
  const _CountrySheet({required this.selected});

  final IsoCode selected;

  @override
  State<_CountrySheet> createState() => _CountrySheetState();
}

class _CountrySheetState extends State<_CountrySheet> {
  static const _frequent = [
    IsoCode.AE,
    IsoCode.EG,
    IsoCode.PK,
    IsoCode.SA,
    IsoCode.IN,
    IsoCode.PH,
  ];
  static final _arabic = CountryLocalizations(const Locale('ar'));
  static final _chinese = CountryLocalizations(const Locale('zh'));
  late final List<IsoCode> _top = {widget.selected, ..._frequent}.toList();
  String _query = '';

  bool _matches(IsoCode region) {
    final code = authCallingCode(region);
    final iso = region.name;
    return [
      code,
      iso,
      authPhoneCountries[region]!.name,
      _arabic.countryName(countryCode: iso),
      _chinese.countryName(countryCode: iso),
      if (region == IsoCode.AE) ...['UAE', 'الامارات', 'امارات'],
      if (region == IsoCode.GB) 'UK',
      if (region == IsoCode.US) 'USA',
    ].whereType<String>().any((value) => value.toLowerCase().contains(_query));
  }

  @override
  Widget build(BuildContext context) {
    final localizations = CountryLocalizations(Localizations.localeOf(context));
    String name(IsoCode region) =>
        localizations.countryName(countryCode: region.name) ??
        authPhoneCountries[region]!.name;
    final all = authPhoneCountries.keys.where(_matches).toList()
      ..sort((left, right) => name(left).compareTo(name(right)));
    final visible = _query.isEmpty
        ? [..._top, ...all.where((region) => !_top.contains(region))]
        : all;
    final close = IconButton(
      tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
      onPressed: () => Navigator.of(context).pop(),
      icon: const Icon(Icons.close),
    );
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: FractionallySizedBox(
        heightFactor: 0.88,
        child: SafeArea(
          top: false,
          child: LayoutBuilder(
            builder: (context, constraints) {
              // Preserve the search field's element as the keyboard opens.
              final compact = constraints.maxHeight < 300;
              return Column(
                children: [
                  if (compact)
                    const SizedBox.shrink()
                  else
                    Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(
                        16,
                        8,
                        4,
                        8,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'auth.phoneRegion'.tr,
                              style: AppText.title.copyWith(fontSize: 17),
                            ),
                          ),
                          close,
                        ],
                      ),
                    ),
                  Padding(
                    padding: EdgeInsets.fromLTRB(16, compact ? 12 : 0, 16, 8),
                    child: TextField(
                      key: const Key('auth-phone-region-search'),
                      decoration: InputDecoration(
                        prefixIcon: const Icon(Icons.search),
                        suffixIcon: compact ? close : null,
                        hintText: 'auth.searchPhoneRegion'.tr,
                      ),
                      onChanged: (query) => setState(
                        () =>
                            _query = normalizeDigits(query)
                                .trim()
                                .toLowerCase(),
                      ),
                    ),
                  ),
                  if (visible.isEmpty)
                    Expanded(
                      child: Center(child: Text('auth.noPhoneRegions'.tr)),
                    )
                  else
                    Expanded(
                      child: ListView.builder(
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        itemCount: visible.length,
                        itemBuilder: (context, index) {
                          final region = visible[index];
                          final selected = region == widget.selected;
                          return ListTile(
                            key: ValueKey('auth-phone-region-${region.name}'),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16,
                            ),
                            horizontalTitleGap: 12,
                            minLeadingWidth: 32,
                            leading: Text(
                              authPhoneCountries[region]!.flagEmoji,
                              style: const TextStyle(fontSize: 22),
                              textScaler: TextScaler.noScaling,
                            ),
                            title: Text(
                              name(region),
                              style: selected
                                  ? AppText.label.copyWith(fontSize: 14)
                                  : AppText.body.copyWith(color: AppColors.ink),
                            ),
                            selectedTileColor: AppColors.sandSoft,
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  authCallingCode(region),
                                  textDirection: TextDirection.ltr,
                                ),
                                const SizedBox(width: 8),
                                SizedBox.square(
                                  dimension: 20,
                                  child: selected
                                      ? const Icon(Icons.check, size: 20)
                                      : null,
                                ),
                              ],
                            ),
                            selected: selected,
                            onTap: () => Navigator.of(context).pop(region),
                          );
                        },
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
