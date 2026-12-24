class PackageCard {
  const PackageCard({
    required this.id,
    required this.title,
    required this.price,
    this.image,
    this.catalogImages = const [],
    this.summary = '',
    this.visits,
    this.validDays,
    this.serviceCount,
    this.originalPrice,
    this.serviceNames = const [],
  });

  final String id;
  final String title;
  final num price;
  final String? image;
  final List<String> catalogImages;
  final String summary;
  final int? visits;
  final int? validDays;
  final int? serviceCount;
  final num? originalPrice;
  final List<String> serviceNames;
}

class PackageGroup {
  const PackageGroup({
    required this.id,
    required this.name,
    required this.cards,
  });

  final String id;
  final String name;
  final List<PackageCard> cards;
}
