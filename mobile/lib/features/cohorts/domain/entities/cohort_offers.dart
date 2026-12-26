/// What a cohort sells: live sessions alone, library alone, both together. Each offer has its own
/// price in dinars; null means it is not sold, 0 that it is free. Same rules as CohortOffers.php.
class CohortOffers {
  static const String liveOnly = 'live_only';
  static const String libraryOnly = 'library_only';
  static const String fullBundle = 'full_bundle';

  final int? live;
  final int? library;
  final int? bundle;

  const CohortOffers({this.live, this.library, this.bundle});

  factory CohortOffers.fromJson(Map<String, dynamic> json) {
    double number(List<String> keys) {
      for (final k in keys) {
        final v = json[k];
        if (v != null) return v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
      }
      return 0;
    }

    bool isTrue(Object? v) => v == true || v == 1 || v == '1';

    final live = number(['live_sessions_price', 'live_price']);
    final library = number(['library_price']);
    final bundle = number(['bundle_price']);
    if (json.containsKey('sells_live')) {
      return CohortOffers(
        live: isTrue(json['sells_live']) ? live.round() : null,
        library: isTrue(json['sells_library']) ? library.round() : null,
        bundle: isTrue(json['sells_bundle']) ? bundle.round() : null,
      );
    }

    final hasLibrary = json['include_library'] ?? json['has_library'];
    return CohortOffers.fromPrices(
      monthly: number(['monthly_price']),
      live: live,
      library: library,
      bundle: bundle,
      hasLibrary: hasLibrary == null || isTrue(hasLibrary),
    );
  }

  /// Data saved before separate offers: an offer with a price is sold.
  factory CohortOffers.fromPrices({
    double monthly = 0,
    double live = 0,
    double library = 0,
    double bundle = 0,
    bool hasLibrary = true,
  }) {
    final lib = hasLibrary ? library : 0.0;
    var alone = live;
    if (alone <= 0) {
      alone = lib > 0 && bundle > 0
          ? (bundle - lib).clamp(0, double.infinity).toDouble()
          : (lib > 0 && monthly <= lib ? 0 : monthly);
    }
    final free = alone <= 0 && lib <= 0;
    return CohortOffers(
      live: free || alone > 0 ? alone.round() : null,
      library: hasLibrary && (free || lib > 0) ? lib.round() : null,
      bundle: hasLibrary && (free || alone > 0) ? (free ? 0 : (bundle > 0 ? bundle : alone + lib).round()) : null,
    );
  }

  int? priceOf(String packageType) => switch (packageType) {
        liveOnly => live,
        libraryOnly => library,
        _ => bundle,
      };

  /// What the student chooses from. Live sessions alone are left out when the bundle adds the
  /// library for the same price.
  List<String> get choices => [
        if (live != null && (live == 0 || live != bundle)) liveOnly,
        if (library != null) libraryOnly,
        if (bundle != null) fullBundle,
      ];

  bool get isFree => (live ?? 0) + (library ?? 0) + (bundle ?? 0) <= 0;

  /// "مجاني", "2500 دج", or "من 1000 دج" when there are several prices.
  String get priceLabel {
    if (isFree) return 'مجاني';
    final prices = {for (final c in choices) priceOf(c)!}.toList()..sort();
    return prices.length == 1 ? '${prices.single} دج' : (prices.first == 0 ? 'يبدأ مجاناً' : 'من ${prices.first} دج');
  }

  static String nameOf(String packageType) => switch (packageType) {
        liveOnly => 'الحصص المباشرة فقط',
        libraryOnly => 'المكتبة فقط',
        'extra_session' => 'حصة إضافية',
        'course' => 'دورة',
        _ => 'الباقة الكاملة (الحصص + المكتبة)',
      };

  static String shortNameOf(String packageType) => switch (packageType) {
        liveOnly => 'الحصص',
        libraryOnly => 'المكتبة',
        _ => 'الحصص + المكتبة',
      };
}
