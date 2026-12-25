import 'package:flutter/material.dart';

/// The mode of transport used to reach the *next* stop on a route.
enum RouteTransport { flight, bus }

/// A single stop along a trip's route (used on the route indicator and the
/// detail page route box). [transportToNext] is the leg leaving this stop —
/// null on the final stop, since there's nowhere left to go.
class TripStop {
  final String city;
  final RouteTransport? transportToNext;
  const TripStop(this.city, {this.transportToNext = RouteTransport.flight});
}

/// 2026-11-27: a private room the company priced (1-4 people), shown as its
/// own card next to the trip's normal (shared room) card.
class RoomOption {
  final int persons;

  /// "<amount> <currency>", same format as [Trip.price] (whole room).
  final String price;
  const RoomOption(this.persons, this.price);
}

/// 2026-12-25: Egypt trips are sold per person by room type (6 … 1 beds).
class BedOption {
  final int beds;

  /// "<amount> <currency>" for ONE person.
  final String price;

  /// «سعر الفرد في غرفة 3 أسرّة», written by the server in the app's language.
  final String label;
  const BedOption(this.beds, this.price, this.label);
}

/// Generic trip/program shown on cards and the detail page.
/// Mirrors the `data` object passed into `openDetail()` in rehlaty.html.
class Trip {
  /// Backend trip id — null for trips that only exist as local seed/demo
  /// data. When present, the detail screen fetches the full record (real
  /// itinerary, dates, images) instead of using placeholder content.
  final int? apiId;
  final String title;
  final String emoji;
  final Gradient bg;
  final String? imageAsset;
  final String? iconAsset;
  /// A real photo URL from the backend — takes priority over [imageAsset]/
  /// [iconAsset]/[emoji] wherever the trip image is shown.
  final String? networkImage;
  final String hotel;
  final String stars;
  final String type;
  final String days;
  final String travelers;
  final String price;
  final String date;
  final String provider;
  /// Company logo URL (null → the card shows the name's first letter).
  final String? providerLogo;
  final String dest;
  final bool vip;
  final bool premium;

  /// Trip belongs to a featured company (active subscription) — listed first.
  final bool featured;
  final bool isGreen;
  final Color accent;
  final List<TripStop> stops;
  final List<String> feats;
  final String countryCode; // home/departure-market country, e.g. 'EG', 'SA'
  final String programType; // 'trip.program.umrah' | 'umrahHajj' | 'hajj'
  /// '32' | '49' passengers, or null.
  final String? busType;
  /// Card photos (swipe strip) and the first company video (muted autoplay).
  final List<String> gallery;
  final String? cardVideo;
  /// The trip's real backend departure city id — used to sort a country's
  /// trip list so the customer's selected departure city (if any) comes
  /// first, without excluding the rest of the country's trips. Null for
  /// local seed/demo trips.
  final int? departureCityId;
  /// Server flag: departs from the user's city or one within 150 km
  /// (null = the server couldn't tell where the user is).
  final bool? nearYou;
  /// Saudi «باصات ذهاب / عودة» (2026-11-24): 'go' | 'return', priced at the office's one-way price.
  final String? oneWayLeg;

  /// Bus times («13:00») the office set; empty = not set (2026-12-25).
  final List<String> departureTimes;
  final List<String> returnTimes;

  /// Private rooms the company priced (from the API's room_options).
  final List<RoomOption> roomOptions;

  /// Set on a private-room card: the room size; booking opens with that many
  /// people and «غرفة خاصة» ticked (the customer can still change both).
  final int? roomPersons;

  /// Room types priced per person (empty = not sold by room type), the card's own type and its text.
  final List<BedOption> bedOptions;
  final int? beds;
  String? get bedLabel {
    for (final o in bedOptions) {
      if (o.beds == beds) return o.label;
    }
    return null;
  }

  /// Bus seats: 'am' day bus | 'pm' evening bus; null = the office has one bus.
  final String? legPart;

  const Trip({
    this.apiId,
    required this.title,
    required this.emoji,
    required this.bg,
    this.imageAsset,
    this.iconAsset,
    this.networkImage,
    required this.hotel,
    required this.stars,
    required this.type,
    required this.days,
    required this.travelers,
    required this.price,
    required this.date,
    required this.provider,
    this.providerLogo,
    required this.dest,
    this.vip = false,
    this.premium = false,
    this.featured = false,
    this.isGreen = false,
    required this.accent,
    this.stops = const [],
    this.feats = const [],
    this.countryCode = 'EG',
    this.programType = 'trip.program.umrah',
    this.busType,
    this.gallery = const [],
    this.cardVideo,
    this.departureCityId,
    this.nearYou,
    this.oneWayLeg,
    this.departureTimes = const [],
    this.returnTimes = const [],
    this.roomOptions = const [],
    this.roomPersons,
    this.bedOptions = const [],
    this.beds,
    this.legPart,
  });

  /// The same trip as a private-room card for [r].
  Trip withRoom(RoomOption r) => _card(r.price, roomPersons: r.persons, beds: beds);

  /// The same trip as the card of room type [o].
  Trip withBeds(BedOption o) => _card(o.price, roomPersons: roomPersons, beds: o.beds);

  Trip _card(String price, {int? roomPersons, int? beds}) => Trip(
        apiId: apiId,
        title: title,
        emoji: emoji,
        bg: bg,
        imageAsset: imageAsset,
        iconAsset: iconAsset,
        networkImage: networkImage,
        hotel: hotel,
        stars: stars,
        type: type,
        days: days,
        travelers: travelers,
        price: price,
        date: date,
        provider: provider,
        providerLogo: providerLogo,
        dest: dest,
        vip: vip,
        premium: premium,
        featured: featured,
        isGreen: isGreen,
        accent: accent,
        stops: stops,
        feats: feats,
        countryCode: countryCode,
        programType: programType,
        busType: busType,
        gallery: gallery,
        cardVideo: cardVideo,
        departureCityId: departureCityId,
        nearYou: nearYou,
        oneWayLeg: oneWayLeg,
        departureTimes: departureTimes,
        returnTimes: returnTimes,
        roomOptions: roomOptions,
        roomPersons: roomPersons,
        bedOptions: bedOptions,
        beds: beds,
        legPart: legPart,
      );
}

/// All the trips first, then one card per private room they offer (2026-11-27).
List<Trip> expandRoomCards(Iterable<Trip> trips) {
  final list = trips.toList();
  return [
    ...list,
    for (final t in list)
      if (t.roomPersons == null && t.oneWayLeg == null)
        for (final r in t.roomOptions) t.withRoom(r),
    for (final t in list)
      for (final o in t.bedOptions)
        if (o.beds != t.beds) t.withBeds(o),
  ];
}
