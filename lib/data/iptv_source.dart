/// Quita las direcciones del texto del error, porque pueden llevar usuario y contraseña.
String safeError(Object e) =>
    '$e'.replaceAll(RegExp(r'https?://\S+'), '[url]');

class Category {
  final String id;
  final String name;
  Category(this.id, this.name);
}

class Channel {
  final String id;
  final String name;
  final String categoryId;
  final String url;
  final String? epgId;
  final String? logo;
  Channel(this.id, this.name, this.categoryId, this.url, {this.epgId, this.logo});
}

class Movie {
  final String id;
  final String name;
  final String categoryId;
  final String url;
  final String? icon;
  final String? rating;
  final int? added;
  Movie({
    required this.id,
    required this.name,
    required this.categoryId,
    required this.url,
    this.icon,
    this.rating,
    this.added,
  });
}

class MovieInfo {
  final String? plot;
  final String? cast;
  final String? director;
  final String? genre;
  final String? releaseDate;
  final String? duration;
  MovieInfo({
    this.plot,
    this.cast,
    this.director,
    this.genre,
    this.releaseDate,
    this.duration,
  });
}

class AccountInfo {
  final String? status;
  final DateTime? expDate;
  final int? activeCons;
  final int? maxConnections;
  AccountInfo({
    this.status,
    this.expDate,
    this.activeCons,
    this.maxConnections,
  });
}

abstract class IptvSource {
  bool get supportsVod;
  String? get detectedEpgUrl => null;
  AccountInfo? get accountInfo => null;
  Future<void> clearCache() async {}
  Future<bool> login();
  Future<List<Category>> liveCategories();
  Future<List<Channel>> liveStreams();
  Future<List<Category>> vodCategories();
  Future<List<Movie>> movies();
  Future<MovieInfo?> movieInfo(Movie m);
  Future<List<Category>> seriesCategories();
  Future<List<Series>> seriesList();
  Future<List<Episode>> episodes(Series s);
  String? restoreUrl(String path);
}

class Series {
  final String id, name, categoryId;
  final String? cover, plot, rating;
  final int? added;
  Series({required this.id, required this.name, required this.categoryId,
      this.cover, this.plot, this.rating, this.added});
}

class Episode {
  final String id, title, url;
  final int season, number;
  Episode({required this.id, required this.title, required this.url,
      required this.season, required this.number});
}