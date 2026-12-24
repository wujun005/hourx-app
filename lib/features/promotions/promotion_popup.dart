import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/promotions/popup_promotions.dart';

final promotionRouteObserver = RouteObserver<PageRoute<dynamic>>();
const _offerGreen = Color(0xFF086946);
const _offerSoft = Color(0xFFEAF6EF);

class PromotionPopupHost extends StatefulWidget {
  const PromotionPopupHost({
    super.key,
    this.page,
    this.suspended = false,
    required this.child,
  });

  final String? page;
  final bool suspended;
  final Widget child;

  @override
  State<PromotionPopupHost> createState() => _PromotionPopupHostState();
}

class _PromotionPopupHostState extends State<PromotionPopupHost>
    with RouteAware {
  PageRoute<dynamic>? _route;
  Timer? _timer;
  VoidCallback? _resume;
  int _revision = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is PageRoute<dynamic> && _route != route) {
      promotionRouteObserver.unsubscribe(this);
      _route = route;
      promotionRouteObserver.subscribe(this, route);
    }
  }

  @override
  void didUpdateWidget(covariant PromotionPopupHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.page != oldWidget.page) {
      _reload();
    } else if (widget.suspended != oldWidget.suspended) {
      if (widget.suspended) {
        _timer?.cancel();
        _timer = null;
      } else {
        _resume?.call();
      }
    }
  }

  @override
  void didPush() => _reload();

  @override
  void didPopNext() => _reload();

  @override
  void didPushNext() => _cancel();

  @override
  void didPop() => _cancel();

  @override
  void dispose() {
    promotionRouteObserver.unsubscribe(this);
    _cancel();
    super.dispose();
  }

  void _cancel() {
    _timer?.cancel();
    _timer = null;
    _resume = null;
    _revision++;
  }

  void _reload() {
    _cancel();
    final page = widget.page;
    if (page == null || !Get.isRegistered<PopupPromotions>()) return;
    final promotions = Get.find<PopupPromotions>();
    final auth = Get.find<AuthController>();
    final revision = _revision;
    final authRevision = auth.revision;
    final signedIn = auth.isLoggedIn;
    bool current() =>
        mounted &&
        _revision == revision &&
        auth.revision == authRevision &&
        auth.isLoggedIn == signedIn;
    unawaited(() async {
      final card = await promotions.load(page, signedIn: signedIn);
      if (!current() || card == null) return;
      void schedule() {
        if (!current() || widget.suspended) return;
        _timer?.cancel();
        _timer = Timer(card.delay, () async {
          _timer = null;
          if (widget.suspended) return;
          _resume = null;
          if (!current() ||
              _route?.isCurrent != true ||
              !promotions.canShow(card)) {
            return;
          }
          unawaited(promotions.impression(card));
          final accepted = await showPromotionPopup(context, card);
          unawaited(promotions.seen(card));
          if (accepted == true && current() && _route?.isCurrent == true) {
            unawaited(promotions.click(card));
            promotions.open(card);
          }
        });
      }

      _resume = schedule;
      schedule();
    }());
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

Future<bool?> showPromotionPopup(
  BuildContext context,
  PopupPromotion card, {
  ImageProvider<Object>? imageProvider,
}) => showDialog<bool>(
  context: context,
  barrierColor: const Color(0x7306182F),
  builder: (context) =>
      _PromotionPopup(card: card, customImageProvider: imageProvider),
);

class _PromotionPopup extends StatefulWidget {
  const _PromotionPopup({required this.card, this.customImageProvider});

  final PopupPromotion card;
  final ImageProvider<Object>? customImageProvider;

  @override
  State<_PromotionPopup> createState() => _PromotionPopupState();
}

class _PromotionPopupState extends State<_PromotionPopup> {
  ImageProvider<Object>? _provider;
  ImageStream? _stream;
  bool _failed = false;
  bool _resolving = false;
  late final _listener = ImageStreamListener((image, _) {
    image.dispose();
  }, onError: (_, _) => _updateArtwork(() => _failed = true));

  void _updateArtwork(VoidCallback update) {
    if (_resolving) {
      update();
    } else if (mounted) {
      setState(update);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final image = widget.card.imageUrl(
      Localizations.localeOf(context).languageCode,
    );
    final provider =
        widget.customImageProvider ??
        (image.isEmpty ? null : NetworkImage(image));
    if (provider == _provider) return;
    _stream?.removeListener(_listener);
    _provider = provider;
    _failed = false;
    _resolving = true;
    _stream = provider?.resolve(createLocalImageConfiguration(context))
      ?..addListener(_listener);
    _resolving = false;
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final card = widget.card;
    final locale = Localizations.localeOf(context).languageCode;
    final title = card.copy('title', locale, card.title);
    final subtitle = card.copy('subtitle', locale);
    final eyebrow = card.copy('eyebrow', locale);
    final badge = card.copy('badge', locale);
    final label = card.copy('button', locale);
    final alt = card.copy('alt', locale);
    final image = _failed ? null : _provider;
    final hasAction = label.isNotEmpty || card.linkType != 0;
    final tag = badge.isNotEmpty ? badge : eyebrow;
    final panelMaxHeight = math.min(
      420.0,
      MediaQuery.sizeOf(context).height * .68,
    );

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      backgroundColor: image == null ? AppColors.paper : AppColors.ink,
      surfaceTintColor: Colors.transparent,
      elevation: 12,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: Semantics(
        scopesRoute: true,
        namesRoute: true,
        explicitChildNodes: true,
        label: title.isEmpty ? 'promotion.title'.tr : title,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 340, maxHeight: panelMaxHeight),
          child: SizedBox(
            height: image == null ? null : panelMaxHeight,
            width: double.infinity,
            child: Stack(
              children: [
                if (image != null) ...[
                  Positioned.fill(
                    child: Image(
                      image: image,
                      fit: BoxFit.cover,
                      semanticLabel: alt.isEmpty ? null : alt,
                      excludeFromSemantics: alt.isEmpty,
                      errorBuilder: (_, _, _) =>
                          const ColoredBox(color: AppColors.ink),
                    ),
                  ),
                  const Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Color(0x7306182F),
                            Color(0x6606182F),
                            Color(0xF506182F),
                          ],
                          stops: [0, .32, 1],
                        ),
                      ),
                    ),
                  ),
                ],
                Column(
                  mainAxisSize: image == null
                      ? MainAxisSize.min
                      : MainAxisSize.max,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(
                        16,
                        8,
                        8,
                        4,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: tag.isEmpty
                                  ? null
                                  : Container(
                                      decoration: BoxDecoration(
                                        color: _offerSoft,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 4,
                                      ),
                                      child: Text(
                                        tag,
                                        style: AppText.label.copyWith(
                                          color: _offerGreen,
                                          fontSize: 12,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton(
                            tooltip: MaterialLocalizations.of(context)
                                .closeButtonTooltip,
                            onPressed: () => Navigator.of(context).pop(false),
                            style: IconButton.styleFrom(
                              fixedSize: const Size.square(44),
                              padding: EdgeInsets.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            icon: DecoratedBox(
                              decoration: BoxDecoration(
                                color: AppColors.paper,
                                border: image == null
                                    ? Border.all(color: AppColors.line)
                                    : null,
                                shape: BoxShape.circle,
                              ),
                              child: const SizedBox.square(
                                dimension: 28,
                                child: Icon(
                                  Icons.close_rounded,
                                  color: AppColors.ink,
                                  size: 17,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    // Keep the close control and action outside the scrollable
                    // copy, including when the title wraps at large text sizes.
                    Flexible(
                      fit: image == null ? FlexFit.loose : FlexFit.tight,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                        child: Align(
                          alignment: AlignmentDirectional.bottomStart,
                          heightFactor: 1,
                          child: SingleChildScrollView(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (eyebrow.isNotEmpty && eyebrow != tag) ...[
                                  Text(
                                    image == null
                                        ? eyebrow
                                        : eyebrow.toUpperCase(),
                                    style: AppText.eyebrow.copyWith(
                                      color: image == null
                                          ? _offerGreen
                                          : const Color(0xFFB9E8D5),
                                      fontSize: 11,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                ],
                                if (title.isNotEmpty)
                                  Text(
                                    title,
                                    style: AppText.title.copyWith(
                                      color: image == null
                                          ? AppColors.ink
                                          : AppColors.paper,
                                      fontSize: image == null ? 20 : 22,
                                      height: 1.18,
                                    ),
                                  ),
                                if (subtitle.isNotEmpty) ...[
                                  if (title.isNotEmpty)
                                    const SizedBox(height: 6),
                                  Text(
                                    subtitle,
                                    style: AppText.body.copyWith(
                                      color: image == null
                                          ? AppColors.mist
                                          : AppColors.paper,
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (hasAction)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                        child: FilledButton(
                          onPressed: () => Navigator.of(context).pop(true),
                          style: FilledButton.styleFrom(
                            backgroundColor: image == null
                                ? AppColors.ink
                                : AppColors.paper,
                            foregroundColor: image == null
                                ? AppColors.paper
                                : AppColors.ink,
                            minimumSize: const Size.fromHeight(44),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            textStyle: AppText.button.copyWith(fontSize: 14),
                          ),
                          child: Row(
                            children: [
                              const SizedBox(width: 18),
                              Expanded(
                                child: Text(
                                  label.isEmpty ? 'promotion.view'.tr : label,
                                  textAlign: TextAlign.center,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const Icon(Icons.arrow_forward_rounded, size: 18),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
