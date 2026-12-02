class AnimeDetail {
  final String title;
  final String slug;
  final String thumb;
  final List<String> sinopsis;
  final List<String> detail;
  final List<Episode> episodes;

  AnimeDetail({
    required this.title,
    this.slug = '',
    required this.thumb,
    required this.sinopsis,
    required this.detail,
    required this.episodes,
  });

  factory AnimeDetail.fromJson(Map<String, dynamic> json) {
    final rawEpisodes = (json['episodes'] ?? json['episode_list']) as List?;
    final parsedEpisodes = rawEpisodes != null
        ? rawEpisodes
            .whereType<Map<String, dynamic>>()
            .map((e) => Episode.fromJson(e))
            .toList()
        : <Episode>[];

    final List<String> parsedSinopsis;
    if (json['sinopsis'] is List) {
      parsedSinopsis = (json['sinopsis'] as List).map((e) => e.toString()).toList();
    } else if (json['synopsis'] != null &&
        json['synopsis'].toString().trim().isNotEmpty) {
      parsedSinopsis = [json['synopsis'].toString().trim()];
    } else {
      parsedSinopsis = [];
    }

    final List<String> parsedDetail;
    if (json['detail'] is List) {
      parsedDetail = (json['detail'] as List).map((e) => e.toString()).toList();
    } else {
      parsedDetail = [];
      final status = (json['status'] ?? '').toString().trim();
      final type = (json['type'] ?? '').toString().trim();
      final year = (json['year'] ?? '').toString().trim();
      final genres = json['genres'] is List
          ? (json['genres'] as List).map((e) => e.toString()).where((e) => e.isNotEmpty).join(', ')
          : '';
      final totalEp = json['episode_count'] ?? parsedEpisodes.length;

      if (status.isNotEmpty) parsedDetail.add('Status: $status');
      if (type.isNotEmpty) parsedDetail.add('Tipe: $type');
      if (year.isNotEmpty) parsedDetail.add('Tahun Rilis: $year');
      if (genres.isNotEmpty) parsedDetail.add('Genre: $genres');
      parsedDetail.add('Total Episode: $totalEp');
    }

    return AnimeDetail(
      title: (json['title'] ?? 'No Title').toString(),
      slug: (json['slug'] ?? json['endpoint'] ?? '').toString(),
      thumb: (json['thumb'] ?? '').toString(),
      sinopsis: parsedSinopsis,
      detail: parsedDetail,
      episodes: parsedEpisodes,
    );
  }
}

class Episode {
  final String title;
  final String endpoint;
  final String date;

  Episode({required this.title, required this.endpoint, required this.date});

  factory Episode.fromJson(Map<String, dynamic> json) {
    return Episode(
      title: (json['episode_title'] ?? 'No Title').toString(),
      endpoint: (json['episode_id'] ?? json['episode_endpoint'] ?? '').toString(),
      date: (json['date'] ?? json['episode_date'] ?? 'Unknown Date').toString(),
    );
  }
}

extension AnimeDetailProxy on AnimeDetail {
  String proxyThumb(String baseUrl) {
    if (thumb.isEmpty) return '';
    final encoded = Uri.encodeComponent(thumb);
    return '$baseUrl/proxy-image?url=$encoded';
  }

  /// Extracts parsed genre labels from [detail] rows (`Genre: A, B`).
  List<String> get genres {
    final result = <String>[];
    for (final row in detail) {
      final lower = row.toLowerCase();
      if (lower.startsWith('genre:')) {
        final raw = row.substring(row.indexOf(':') + 1);
        for (final g in raw.split(',')) {
          final clean = g.trim();
          if (clean.isNotEmpty && !result.contains(clean)) {
            result.add(clean);
          }
        }
      }
    }
    return result;
  }

  /// Extracts series format (`TV`, `Movie`, `OVA`, etc.) from [detail] rows.
  String get animeType {
    for (final row in detail) {
      final lower = row.toLowerCase();
      if (lower.startsWith('tipe:') || lower.startsWith('type:')) {
        return row.substring(row.indexOf(':') + 1).trim();
      }
    }
    return '';
  }
}
