import 'package:flutter/widgets.dart';

/// The Vant glyphs used by the English H5 navigation and checkout.
abstract final class HourxIcons {
  static const _family = 'HourxIcons';

  static const home = IconData(0xe6ca, fontFamily: _family);
  static const cart = IconData(0xe681, fontFamily: _family);
  static const profile = IconData(0xe69f, fontFamily: _family);
  static const search = IconData(0xe710, fontFamily: _family);
  static const back = IconData(
    0xe668,
    fontFamily: _family,
    matchTextDirection: true,
  );
  static const next = IconData(
    0xe660,
    fontFamily: _family,
    matchTextDirection: true,
  );
  static const services = IconData(0xe665, fontFamily: _family);
  static const remove = IconData(0xe6a6, fontFamily: _family);
}
