/// Extra facts a detail page shows about a station or swap point.
class OutletInfo {
  final String? operatorName;
  final int? reliability; // 0 to 100, null until there is enough use
  final num? reviewStars;
  final int reviewCount;
  final List<dynamic> upcomingPrices;

  const OutletInfo({
    this.operatorName,
    this.reliability,
    this.reviewStars,
    this.reviewCount = 0,
    this.upcomingPrices = const [],
  });

  factory OutletInfo.fromJson(Map<String, dynamic> json) => OutletInfo(
        operatorName: json['operatorName'] as String?,
        reliability: (json['reliability'] as num?)?.toInt(),
        reviewStars: json['reviewStars'] as num?,
        reviewCount: (json['reviewCount'] as num?)?.toInt() ?? 0,
        upcomingPrices: json['upcomingPrices'] as List? ?? const [],
      );
}

/// A rating of 0 means nothing has been measured yet.
String ratingLabel(double rating) => rating == 0 ? 'New' : rating.toStringAsFixed(1);
