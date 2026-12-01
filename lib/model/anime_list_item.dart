class AnimeListItem {
  final String title;
  final String endpoint;
  final String thumb;
  final String? rating;

  AnimeListItem({
    required this.title,
    required this.endpoint,
    required this.thumb,
    this.rating,
  });

  factory AnimeListItem.fromJson(Map<String, dynamic> json) {
    final badge = (json['day'] ?? '').toString().trim();
    return AnimeListItem(
      title: (json['title'] ?? 'Unknown').toString(),
      endpoint: (json['endpoint'] ?? json['slug'] ?? '').toString(),
      thumb: (json['thumb'] ?? '').toString(),
      rating: json['rating']?.toString() ?? (badge.isNotEmpty ? badge : null),
    );
  }
}
