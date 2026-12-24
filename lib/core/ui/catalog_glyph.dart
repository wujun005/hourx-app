import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:hourx_app/app/theme/app_theme.dart';

/// Category mark from the catalog API. H5 tints these to the brand ink.
class CatalogGlyph extends StatelessWidget {
  const CatalogGlyph({
    super.key,
    required this.url,
    this.size = 22,
    this.tint = true,
    this.color = AppColors.ink,
    this.fallbackIcon = Icons.home_repair_service_outlined,
  });

  final String? url;
  final double size;
  final bool tint;
  final Color color;
  final IconData fallbackIcon;

  @override
  Widget build(BuildContext context) {
    final address = url?.trim() ?? '';
    final fallback = Icon(fallbackIcon, size: size, color: color);
    if (address.isEmpty) return fallback;
    final filter = ColorFilter.mode(color, BlendMode.srcIn);
    if (_svg(address)) {
      return SvgPicture.network(
        address,
        width: size,
        height: size,
        fit: BoxFit.contain,
        colorFilter: tint ? filter : null,
        placeholderBuilder: (_) => SizedBox(width: size, height: size),
        errorBuilder: (_, _, _) => fallback,
      );
    }
    final image = Image.network(
      address,
      width: size,
      height: size,
      fit: BoxFit.contain,
      errorBuilder: (_, _, _) => fallback,
    );
    if (!tint) return image;
    return ColorFiltered(colorFilter: filter, child: image);
  }

  static bool _svg(String address) {
    final path =
        Uri.tryParse(address)?.path.toLowerCase() ?? address.toLowerCase();
    return path.endsWith('.svg');
  }
}
