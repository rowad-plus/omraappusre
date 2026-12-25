import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show NumberFormat;
import '../core/theme/trip_tier_style.dart';
import '../l10n/translations.dart';
import 'trip.dart';

/// A result row on the Umrah results (search) page — needs a numeric
/// price/rating so it can be sorted/filtered, unlike the display-only [Trip].
class UmrahResult {
  /// Backend trip id — null for local seed/demo results. When present, the
  /// detail screen fetches the full real record instead of placeholders.
  final int? apiId;
  final String id;
  final String name;
  final String emoji;
  final Gradient bg;
  /// A real photo URL from the backend — takes priority over [emoji]
  /// wherever the result image is shown.
  final String? networkImage;
  final String hotel;
  final String stars;
  final int rating;
  final String type; // 'VIP' | 'مميزة' | 'اقتصادية'
  final String days;
  final String travelers;
  final int price;
  final String currency;
  final String provider;
  final Color providerColor;
  final String providerLetter;
  /// Company logo URL — shown instead of the letter tile when present.
  final String? providerLogo;
  final bool vip;
  final bool premium;
  final bool featured;
  final List<String> feats;
  final List<TripStop> stops;
  final String countryCode;
  final String programType; // 'trip.program.umrah' | 'umrahHajj' | 'hajj'
  /// '32' | '49' passengers, or null.
  final String? busType;

  /// Private-room prices by head count, and — on a room card — its size (2026-11-28).
  final Map<int, double> roomOptions;
  final int? roomPersons;

  /// Room types priced per person (2026-12-25) and the type of this card.
  final List<BedOption> bedOptions;
  final int? beds;
  String? get bedLabel {
    for (final o in bedOptions) {
      if (o.beds == beds) return o.label;
    }
    return null;
  }

  /// Ticket card (2026-12-04): first bus departure / return time, pay-at-bus, guide, one-way leg.
  final String? depTime;
  final String? retTime;
  final bool payAtBus;
  final bool hasGuide;
  final String? oneWayLeg;

  const UmrahResult({
    this.apiId,
    required this.id,
    required this.name,
    required this.emoji,
    required this.bg,
    this.networkImage,
    required this.hotel,
    required this.stars,
    required this.rating,
    required this.type,
    required this.days,
    required this.travelers,
    required this.price,
    this.currency = 'trip.currency.pound',
    required this.provider,
    required this.providerColor,
    required this.providerLetter,
    this.providerLogo,
    this.vip = false,
    this.premium = false,
    this.featured = false,
    this.feats = const [],
    this.stops = const [],
    this.countryCode = 'EG',
    this.programType = 'trip.program.umrah',
    this.busType,
    this.roomOptions = const {},
    this.roomPersons,
    this.bedOptions = const [],
    this.beds,
    this.depTime,
    this.retTime,
    this.payAtBus = false,
    this.hasGuide = false,
    this.oneWayLeg,
  });

  /// The same trip as a «غرفة خاصة لـ n» card at the whole-room price.
  UmrahResult withRoom(int persons, double roomPrice) =>
      _card('$id-room$persons', roomPrice.toInt(), roomPersons: persons, beds: beds);

  /// The same trip as the card of room type [o] (price per person).
  UmrahResult withBeds(BedOption o) => _card(
      '$id-beds${o.beds}', int.tryParse(o.price.split(' ').first.replaceAll(',', '')) ?? price,
      roomPersons: roomPersons, beds: o.beds);

  UmrahResult _card(String id, int price, {int? roomPersons, int? beds}) => UmrahResult(
        apiId: apiId,
        id: id,
        name: name,
        emoji: emoji,
        bg: bg,
        networkImage: networkImage,
        hotel: hotel,
        stars: stars,
        rating: rating,
        type: type,
        days: days,
        travelers: travelers,
        price: price,
        currency: currency,
        provider: provider,
        providerColor: providerColor,
        providerLetter: providerLetter,
        providerLogo: providerLogo,
        vip: vip,
        premium: premium,
        featured: featured,
        feats: feats,
        stops: stops,
        countryCode: countryCode,
        programType: programType,
        busType: busType,
        roomOptions: roomOptions,
        roomPersons: roomPersons,
        bedOptions: bedOptions,
        beds: beds,
        depTime: depTime,
        retTime: retTime,
        payAtBus: payAtBus,
        hasGuide: hasGuide,
        oneWayLeg: oneWayLeg,
      );

  Trip toTrip({required String date}) => Trip(
        apiId: apiId,
        title: name,
        emoji: emoji,
        bg: bg,
        networkImage: networkImage,
        hotel: hotel.isEmpty ? provider : hotel,
        stars: stars,
        type: vip
            ? 'trip.type.umrahVip'
            : premium
                ? 'trip.type.premium'
                : travelers == 'economy'
                    ? 'trip.type.economy'
                    : 'trip.type.umrah',
        days: days,
        travelers: travelers,
        price: '${NumberFormat('#,##0', 'en').format(price)} ${tr(currency)}',
        date: date,
        provider: provider,
        dest: 'city.makkah',
        vip: vip,
        premium: premium,
        featured: featured,
        isGreen: true,
        accent: TripTierStyle.of(vip: vip, premium: premium).accent,
        stops: stops,
        feats: feats,
        countryCode: countryCode,
        roomOptions: [
          for (final e in (roomOptions.entries.toList()..sort((a, b) => a.key.compareTo(b.key))))
            RoomOption(e.key, '${NumberFormat('#,##0', 'en').format(e.value)} ${tr(currency)}'),
        ],
        roomPersons: roomPersons,
        bedOptions: bedOptions,
        beds: beds,
      );
}
