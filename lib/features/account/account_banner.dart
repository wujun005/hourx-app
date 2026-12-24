import 'package:flutter/material.dart';
import 'package:hourx_app/app/theme/app_theme.dart';

class AccountBanner extends StatelessWidget {
  const AccountBanner({
    super.key,
    required this.name,
    required this.details,
    this.onTap,
  });

  final String name;
  final List<String> details;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final initials = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .take(2)
        .map((part) => part.characters.first)
        .join()
        .toUpperCase();
    return Material(
      color: AppColors.ink,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: CustomPaint(
          painter: const _BackdropGrid(),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                ExcludeSemantics(
                  child: CircleAvatar(
                    radius: 28,
                    backgroundColor: AppColors.canvas,
                    foregroundColor: AppColors.ink,
                    child: Text(
                      initials,
                      style: AppText.title.copyWith(fontSize: 18),
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: AppText.title.copyWith(
                          color: AppColors.paper,
                          fontSize: 22,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Wrap(
                        spacing: 16,
                        runSpacing: 2,
                        children: [
                          for (final detail in details)
                            Text(
                              detail,
                              style: AppText.body.copyWith(
                                color: AppColors.heroMuted,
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
        ),
      ),
    );
  }
}

class _BackdropGrid extends CustomPainter {
  const _BackdropGrid();

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()..color = AppColors.sand.withValues(alpha: .06);
    for (var x = 48.0; x < size.width; x += 48) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), line);
    }
    for (var y = 48.0; y < size.height; y += 48) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), line);
    }
  }

  @override
  bool shouldRepaint(_BackdropGrid oldDelegate) => false;
}
