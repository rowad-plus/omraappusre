/// 2026-12-01: the user wants the Saudi currency shown as just «ريال»
/// (not «ريال سعودي»). Other riyals (قطري، عماني…) keep their full name.
String shortCurrency(String currency) =>
    currency.trim() == 'ريال سعودي' ? 'ريال' : currency;

/// 2026-12-01: offices sometimes type several hotels in the hotel field
/// («أم مينيليوم، فوكو، …»). Cards show the first one only; the trip page
/// lists them all under «الفنادق المقترحة».
String firstHotel(String hotels) {
  final first = hotels.split(RegExp(r'[،,]')).first.trim();
  return first.isEmpty ? hotels.trim() : first;
}
