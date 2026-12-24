import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/core/widgets/hourx_widgets.dart';

/// Catalog information stays optional: absent metadata never becomes a promise.
class PackageFacts extends StatelessWidget {
  const PackageFacts({super.key, this.visits, this.validDays, this.services});
  final int? visits;
  final int? validDays;
  final int? services;

  @override
  Widget build(BuildContext context) {
    final facts = <({int value, String label})>[
      if (visits case final value? when value > 0)
        (value: value, label: 'pkg.factVisits'.tr),
      if (validDays case final value? when value > 0)
        (value: value, label: 'pkg.factDays'.tr),
      if (services case final value? when value > 0)
        (value: value, label: 'pkg.factServices'.tr),
    ];
    if (facts.isEmpty) return const SizedBox.shrink();
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.sandSoft,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final stacked =
                constraints.maxWidth / facts.length <
                MediaQuery.textScalerOf(context).scale(12) * 6.4;
            final caption = AppText.label.copyWith(
              color: AppColors.mist,
              fontSize: 12,
            );
            if (stacked) {
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Column(
                  spacing: 8,
                  children: [
                    for (final fact in facts)
                      HourxAmountRow(
                        label: fact.label,
                        amount: '${fact.value}',
                        labelStyle: caption,
                        amountStyle: AppText.price.copyWith(fontSize: 16),
                      ),
                  ],
                ),
              );
            }
            return IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (index, fact) in facts.indexed) ...[
                    if (index > 0)
                      const VerticalDivider(width: 1, color: AppColors.line),
                    Expanded(
                      child: Semantics(
                        container: true,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Column(
                            children: [
                              Text(
                                '${fact.value}',
                                style: AppText.price.copyWith(
                                  fontSize: 20,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                fact.label,
                                textAlign: TextAlign.center,
                                style: caption,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class PackageArtwork extends StatelessWidget {
  const PackageArtwork({
    super.key,
    this.url,
    this.height = 190,
    this.radius = 20,
  });
  final String? url;
  final double height;
  final double radius;
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(radius),
    child: SizedBox(
      height: height,
      width: double.infinity,
      child: url?.trim().isNotEmpty == true
          ? Image.network(
              url!,
              fit: BoxFit.cover,
              cacheWidth: 1000,
              errorBuilder: (_, _, _) => const _PackageArtworkPlaceholder(),
              loadingBuilder: (_, child, progress) =>
                  progress == null ? child : const _PackageArtworkPlaceholder(),
            )
          : const _PackageArtworkPlaceholder(),
    ),
  );
}

class _PackageArtworkPlaceholder extends StatelessWidget {
  const _PackageArtworkPlaceholder();
  @override
  Widget build(BuildContext context) => Container(
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [AppColors.ink, Color(0xFF16233B)],
      ),
    ),
    child: Stack(
      children: [
        PositionedDirectional(
          end: -28,
          top: -38,
          child: Container(
            width: 180,
            height: 180,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: Colors.white.withValues(alpha: .10),
                width: 30,
              ),
            ),
          ),
        ),
        Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.home_work_outlined,
                  color: AppColors.sand,
                  size: 48,
                ),
                const SizedBox(height: 12),
                Text(
                  'HOURX HOME',
                  style: AppText.label.copyWith(
                    color: Colors.white,
                    fontSize: 12,
                    letterSpacing: 3,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

class PackageSectionHeading extends StatelessWidget {
  const PackageSectionHeading({
    super.key,
    required this.title,
    this.subtitle,
    this.number,
  });
  final String title;
  final String? subtitle;
  final String? number;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 26, bottom: 14),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (number != null) ...[
          Container(
            constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: AppColors.mintSoft,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Text(
              number!,
              style: AppText.label.copyWith(color: AppColors.ink),
            ),
          ),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: AppText.title.copyWith(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
              if (subtitle?.isNotEmpty == true) ...[
                const SizedBox(height: 5),
                Text(subtitle!, style: AppText.body.copyWith(fontSize: 12)),
              ],
            ],
          ),
        ),
      ],
    ),
  );
}

class PackageInformationTile extends StatelessWidget {
  const PackageInformationTile({
    super.key,
    required this.title,
    required this.child,
    required this.icon,
  });
  final String title;
  final Widget child;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 10),
    decoration: BoxDecoration(
      color: AppColors.paper,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: AppColors.line),
    ),
    clipBehavior: Clip.antiAlias,
    child: ExpansionTile(
      shape: const Border(),
      collapsedShape: const Border(),
      tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
      leading: Icon(icon, color: AppColors.ink, size: 22),
      title: Text(title, style: AppText.label.copyWith(fontSize: 14)),
      children: [
        Align(alignment: AlignmentDirectional.centerStart, child: child),
      ],
    ),
  );
}

String packagePlainText(String value) => value
    .replaceAll(RegExp(r'<[^>]*>'), ' ')
    .replaceAll('&nbsp;', ' ')
    .replaceAll('&amp;', '&')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();
