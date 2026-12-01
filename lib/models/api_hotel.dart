import 'api_trip.dart';
import '../utils/currency_label.dart';

/// 2026-11-30: GET /hotels/{id} — the hotel page shown natively in the app
/// (it used to open the website page in a web view).
class ApiHotelPage {
  final int id;
  final String name;
  final String? city;
  final String? cityName;
  final int? stars;
  final String? distanceHaram;
  final String? address;
  final double? rating;
  final int? ratings;
  final double? lat;
  final double? lng;
  final String? mapsUrl;
  final String? url;
  final List<String> photos;
  final List<String> videos;
  final List<String> photoCredit;
  final double? minPrice;
  final String? currency;
  final List<ApiTrip> trips;
  final List<ApiHotelCompany> companies;
  final List<ApiHotelBrief> others;

  const ApiHotelPage({
    required this.id,
    required this.name,
    this.city,
    this.cityName,
    this.stars,
    this.distanceHaram,
    this.address,
    this.rating,
    this.ratings,
    this.lat,
    this.lng,
    this.mapsUrl,
    this.url,
    this.photos = const [],
    this.videos = const [],
    this.photoCredit = const [],
    this.minPrice,
    this.currency,
    this.trips = const [],
    this.companies = const [],
    this.others = const [],
  });

  static List<String> _strs(dynamic v) =>
      (v as List<dynamic>? ?? const []).map((e) => '$e').where((e) => e.isNotEmpty).toList();

  factory ApiHotelPage.fromJson(Map<String, dynamic> j) {
    final h = (j['hotel'] as Map<String, dynamic>?) ?? const {};
    return ApiHotelPage(
      id: (h['id'] as num?)?.toInt() ?? 0,
      name: '${h['name'] ?? ''}'.trim(),
      city: h['city'] as String?,
      cityName: h['city_name'] as String?,
      stars: (h['stars'] as num?)?.toInt(),
      distanceHaram: h['distance_haram']?.toString(),
      address: h['address'] as String?,
      rating: (h['rating'] as num?)?.toDouble(),
      ratings: (h['ratings'] as num?)?.toInt(),
      lat: (h['lat'] as num?)?.toDouble(),
      lng: (h['lng'] as num?)?.toDouble(),
      mapsUrl: h['maps_url'] as String?,
      url: h['url'] as String?,
      photos: _strs(h['photos']),
      videos: _strs(h['videos']),
      photoCredit: _strs(h['photo_credit']),
      minPrice: (h['min_price'] as num?)?.toDouble(),
      currency: (h['currency'] as String?) == null ? null : shortCurrency(h['currency'] as String),
      trips: [
        for (final t in (j['trips'] as List<dynamic>? ?? const []))
          if (t is Map<String, dynamic>) ApiTrip.fromJson(t),
      ],
      companies: [
        for (final c in (j['companies'] as List<dynamic>? ?? const []))
          if (c is Map<String, dynamic>) ApiHotelCompany.fromJson(c),
      ],
      others: [
        for (final o in (j['others'] as List<dynamic>? ?? const []))
          if (o is Map<String, dynamic>) ApiHotelBrief.fromJson(o),
      ],
    );
  }
}

class ApiHotelCompany {
  final int id;
  final String name;
  final String? logo;
  const ApiHotelCompany({required this.id, required this.name, this.logo});
  factory ApiHotelCompany.fromJson(Map<String, dynamic> j) => ApiHotelCompany(
        id: (j['id'] as num?)?.toInt() ?? 0,
        name: '${j['name'] ?? ''}',
        logo: j['logo'] as String?,
      );
}

class ApiHotelBrief {
  final int id;
  final String name;
  final int? stars;
  final String? distanceHaram;
  final String? image;
  const ApiHotelBrief(
      {required this.id, required this.name, this.stars, this.distanceHaram, this.image});
  factory ApiHotelBrief.fromJson(Map<String, dynamic> j) => ApiHotelBrief(
        id: (j['id'] as num?)?.toInt() ?? 0,
        name: '${j['name'] ?? ''}',
        stars: (j['stars'] as num?)?.toInt(),
        distanceHaram: j['distance_haram']?.toString(),
        image: j['image'] as String?,
      );
}

/// Hotel page id from its website link (…/hotels/41), or null.
int? hotelPageIdFromUrl(String? url) {
  if (url == null) return null;
  final m = RegExp(r'/hotels/(\d+)').firstMatch(url);
  return m == null ? null : int.tryParse(m.group(1)!);
}
