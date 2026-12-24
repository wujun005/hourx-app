import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/routes/app_routes.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/core/ui/links.dart';
import 'package:hourx_app/core/widgets/hourx_widgets.dart';

/// Company information stays available without interrupting booking on Home.
class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) => LocaleRefresh(
    builder: (context) => Scaffold(
      appBar: AppBar(centerTitle: true, title: Text('home.aboutHourx'.tr)),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          _Hero(onBook: () => Get.toNamed(AppRoutes.browse)),
          HomeInfoSections(onBrowse: () => Get.toNamed(AppRoutes.browse)),
        ],
      ),
    ),
  );
}

class _Hero extends StatelessWidget {
  const _Hero({required this.onBook});

  final VoidCallback onBook;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.line),
        ),
        child: Column(
          children: [
            ClipRRect(
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(15),
              ),
              child: Stack(
                children: [
                  Positioned.fill(
                    child: Image.asset(
                      'assets/images/living-room.jpg',
                      fit: BoxFit.cover,
                      alignment: Alignment.centerRight,
                      cacheWidth: 1000,
                    ),
                  ),
                  const Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: AlignmentDirectional.centerStart,
                          end: AlignmentDirectional.centerEnd,
                          colors: [
                            Color(0xCC0D243B),
                            Color(0x660D243B),
                            Color(0x0D0D243B),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(
                      16,
                      28,
                      48,
                      26,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'home.title'.tr,
                          style: AppText.screen.copyWith(
                            color: Colors.white,
                            fontSize: 25,
                            height: 1.2,
                            shadows: const [
                              Shadow(color: Color(0x33000000), blurRadius: 8),
                            ],
                          ),
                        ),
                        const SizedBox(height: 9),
                        Text(
                          'home.subtitle'.tr,
                          style: AppText.body.copyWith(
                            color: Colors.white,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  Row(
                    children: [
                      _TrustPill(
                        icon: Icons.location_on_rounded,
                        label: 'home.trust1'.tr,
                      ),
                      const SizedBox(width: 8),
                      _TrustPill(
                        icon: Icons.verified_user_rounded,
                        label: 'home.trust2'.tr,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton(
                          onPressed: onBook,
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 42),
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            textStyle: AppText.label.copyWith(fontSize: 12),
                          ),
                          child: Text(
                            'home.bookCta'.tr,
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: openWhatsApp,
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 42),
                            padding: const EdgeInsets.symmetric(horizontal: 7),
                            side: const BorderSide(color: AppColors.mint),
                            textStyle: AppText.label.copyWith(fontSize: 11),
                          ),
                          icon: const Icon(
                            Icons.chat_outlined,
                            size: 17,
                            color: AppColors.mint,
                          ),
                          label: Text(
                            'home.whatsapp'.tr,
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                    ],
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

class _TrustPill extends StatelessWidget {
  const _TrustPill({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Row(
        children: [
          DecoratedBox(
            decoration: const BoxDecoration(
              color: AppColors.mintSoft,
              shape: BoxShape.circle,
            ),
            child: Padding(
              padding: const EdgeInsets.all(5),
              child: Icon(icon, color: AppColors.ink, size: 13),
            ),
          ),
          const SizedBox(width: 5),
          Expanded(
            child: Text(
              label,
              style: AppText.label.copyWith(fontSize: 10, height: 1.3),
            ),
          ),
        ],
      ),
    );
  }
}

class HomeInfoSections extends StatelessWidget {
  const HomeInfoSections({super.key, required this.onBrowse});

  final VoidCallback onBrowse;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _Steps(),
        const SizedBox(height: 12),
        const _Why(),
        const SizedBox(height: 16),
        _FinalCta(onBrowse: onBrowse),
      ],
    ),
  );
}

class _Steps extends StatelessWidget {
  const _Steps();

  @override
  Widget build(BuildContext context) {
    const steps = [
      (Icons.touch_app_outlined, 'home.step1t', 'home.step1d'),
      (Icons.event_available_outlined, 'home.step2t', 'home.step2d'),
      (Icons.verified_user_outlined, 'home.step3t', 'home.step3d'),
    ];
    const connector = Divider(
      height: 1,
      thickness: 1,
      color: Color(0x66FFFFFF),
    );

    return Container(
      key: const ValueKey('home-booking-steps'),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: AppColors.ink,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              'home.stepsTitle'.tr,
              style: AppText.pageTitle.copyWith(
                color: AppColors.paper,
                fontSize: 20,
                height: 1.2,
              ),
            ),
          ),
          const SizedBox(height: 12),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (index, (icon, title, detail)) in steps.indexed)
                  Expanded(
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: index == 0
                                  ? const SizedBox.shrink()
                                  : connector,
                            ),
                            Container(
                              height: 38,
                              width: 38,
                              margin: const EdgeInsets.symmetric(horizontal: 7),
                              decoration: BoxDecoration(
                                color: AppColors.sand,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Icon(
                                icon,
                                size: 23,
                                color: AppColors.paper,
                              ),
                            ),
                            Expanded(
                              child: index == steps.length - 1
                                  ? const SizedBox.shrink()
                                  : connector,
                            ),
                          ],
                        ),
                        const SizedBox(height: 7),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Text(
                            title.tr,
                            textAlign: TextAlign.center,
                            style: AppText.label.copyWith(
                              color: AppColors.paper,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const Spacer(),
                        const SizedBox(height: 4),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Text(
                            detail.tr,
                            textAlign: TextAlign.center,
                            style: AppText.body.copyWith(
                              color: AppColors.heroMuted,
                              fontSize: 12,
                              height: 1.25,
                            ),
                          ),
                        ),
                      ],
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

class _Why extends StatelessWidget {
  const _Why();

  @override
  Widget build(BuildContext context) {
    const reasons = [
      (Icons.location_on_outlined, 'home.why1t'),
      (Icons.bolt_rounded, 'home.why2t'),
      (Icons.fact_check_outlined, 'home.why3t'),
    ];
    return Container(
      key: const ValueKey('home-why-hourx'),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: AppColors.paper,
        border: Border.all(color: AppColors.line),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              'home.whyTitle'.tr,
              style: AppText.pageTitle.copyWith(fontSize: 20, height: 1.2),
            ),
          ),
          const SizedBox(height: 10),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (index, (icon, label)) in reasons.indexed) ...[
                  if (index > 0)
                    const VerticalDivider(width: 1, color: AppColors.line),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Column(
                        children: [
                          Icon(icon, size: 24, color: AppColors.ink),
                          const SizedBox(height: 5),
                          Text(
                            label.tr,
                            textAlign: TextAlign.center,
                            style: AppText.label.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FinalCta extends StatelessWidget {
  const _FinalCta({required this.onBrowse});
  final VoidCallback onBrowse;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
    decoration: BoxDecoration(
      color: AppColors.ink,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'home.finalTitle'.tr,
          style: AppText.screen.copyWith(color: AppColors.paper, fontSize: 24),
        ),
        const SizedBox(height: 8),
        Text(
          'home.finalSub'.tr,
          style: AppText.body.copyWith(color: AppColors.heroMuted),
        ),
        const SizedBox(height: 18),
        FilledButton(
          onPressed: onBrowse,
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.paper,
            foregroundColor: AppColors.ink,
            minimumSize: const Size(0, 40),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(11),
            ),
          ),
          child: Text('home.browse'.tr, textAlign: TextAlign.center),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: openWhatsApp,
          style: OutlinedButton.styleFrom(
            backgroundColor: const Color(0x1AFFFFFF),
            foregroundColor: AppColors.paper,
            minimumSize: const Size(0, 40),
            side: const BorderSide(color: Color(0x42FFFFFF)),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(11),
            ),
          ),
          icon: const Icon(Icons.chat_outlined, size: 18),
          label: const Text('WhatsApp'),
        ),
      ],
    ),
  );
}
