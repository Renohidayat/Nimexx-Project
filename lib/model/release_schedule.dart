class ReleaseSchedule {
  final String title;
  final String thumb;
  final String totalEpisode;
  final String updatedOn;
  final String updatedDay;
  final String endpoint;

  ReleaseSchedule({
    required this.title,
    required this.thumb,
    required this.totalEpisode,
    required this.updatedOn,
    required this.updatedDay,
    required this.endpoint,
  });

  factory ReleaseSchedule.fromJson(Map<String, dynamic> json) {
    return ReleaseSchedule(
      title: (json['title'] ?? '').toString(),
      thumb: (json['thumb'] ?? '').toString(),
      totalEpisode: (json['total_episode'] ?? '').toString(),
      updatedOn: (json['updated_on'] ?? json['date'] ?? '').toString(),
      updatedDay: (json['updated_day'] ?? json['day'] ?? '').toString().trim(),
      endpoint: (json['endpoint'] ?? json['slug'] ?? '').toString(),
    );
  }
}

extension AnimeScheduleProxy on ReleaseSchedule {
  String proxyThumb(String baseUrl) {
    if (thumb.isEmpty) return '';
    final encoded = Uri.encodeComponent(thumb);
    return '$baseUrl/proxy-image?url=$encoded';
  }
}
