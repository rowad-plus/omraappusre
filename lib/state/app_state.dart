import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/api_booking.dart';
import '../models/api_company.dart';
import '../models/api_notification.dart';
import '../models/design_option.dart';
import '../models/design_request.dart';
import '../models/api_post.dart';
import '../models/api_tracking.dart';
import '../models/api_hotel.dart';
import '../models/api_trip.dart';
import '../data/country_catalog.dart';
import '../models/country.dart';
import '../models/schedule_result.dart';
import '../services/location_service.dart';
import '../services/api_client.dart';
import '../services/push_service.dart';
import 'locale_state.dart';
import '../state/country_state.dart';

/// Result of sending a login OTP — distinguishes "no account with this
/// phone" from other errors so the UI can offer to switch into registration.
class LoginOtpResult {
  final bool success;
  final bool notRegistered;
  final String? error;
  const LoginOtpResult(
      {required this.success, this.notRegistered = false, this.error});
}

/// Result of creating a booking — carries the new booking's id (needed to
/// then call [AppState.initiatePayment]) and its server-derived payment
/// option alongside the existing error-message shape.
class BookingCreateResult {
  final int? bookingId;
  final String? paymentOption;
  final String? error;

  /// True when the server rejected the token (401) — the local session has
  /// already been cleared, so the caller should open the login sheet.
  final bool unauthorized;

  /// "BK-00123" — quoted in the WhatsApp message.
  final String? ref;
  final String? whatsappNumber;
  final String? tripUrl;
  const BookingCreateResult(
      {this.bookingId,
      this.paymentOption,
      this.error,
      this.unauthorized = false,
      this.ref,
      this.whatsappNumber,
      this.tripUrl});
}

/// One way to pay a booking, priced by the server (total includes the fee).
class PayOption {
  final String method;
  final double feePercent;
  final String total;
  const PayOption(
      {required this.method, required this.feePercent, required this.total});
}

/// Payment methods of one booking, or a display-ready [error].
class PayOptions {
  final List<PayOption> items;
  final String currency;
  final String? error;
  const PayOptions({this.items = const [], this.currency = '', this.error});
}

/// Result of starting a NeoLeap payment — either a hosted payment page URL
/// to open in [NeoLeapPaymentScreen], or a display-ready error message.
class PaymentInitiateResult {
  final String? paymentUrl;
  final String? error;
  const PaymentInitiateResult({this.paymentUrl, this.error});
}

/// Real app-wide session state for the rihlaty customer app, backed by the
/// Front API (Sanctum token auth). Replaces the old static
/// `ValueNotifier<bool> isLoggedIn` placeholder.
class AppState extends ChangeNotifier {
  /// Raised after a booking is made, so the chat button (ChatFab) appears at once.
  static final booked = ValueNotifier<int>(0);

  final ApiClient api = ApiClient();
  static const _tokenPrefsKey = 'rihlaty_api_token';

  bool sessionLoading = true;
  bool isLoggedIn = false;

  int? userId;
  String userName = '';
  String? userEmail;
  String? userPhone;

  /// Profile photo uploaded on the website (`avatar_url`), null if none.
  String? userAvatarUrl;

  void _applyUserPayload(Map<String, dynamic> user) {
    userId = user['id'] as int?;
    userName = user['name'] as String? ?? '';
    userEmail = user['email'] as String?;
    userPhone = user['phone'] as String?;
    userAvatarUrl = user['avatar_url'] as String?;
  }

  void _clearSession() {
    // Back to visitor: keep getting the general (all app users) notifications.
    PushService.instance.registerGuest();
    isLoggedIn = false;
    userId = null;
    userName = '';
    userEmail = null;
    userPhone = null;
    userAvatarUrl = null;
  }

  /// Checks for a saved token from a previous session and tries to restore
  /// the account. Called once on app start.
  Future<void> restoreSession() async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString(_tokenPrefsKey);
    if (token == null) {
      sessionLoading = false;
      notifyListeners();
      return;
    }

    api.setToken(token);
    try {
      final res = await api.get('/me') as Map<String, dynamic>;
      // The backend's auth middleware redirects (not 401) an invalid token,
      // which `http` follows — landing here as a 200 with an unrelated body.
      // A real account payload always has an id, so require that.
      if (res['id'] == null) throw ApiException(401, 'invalid session');
      _applyUserPayload(res);
      isLoggedIn = true;
    } on ApiException catch (e) {
      // Only a genuine "this session is no longer valid" response (401,
      // including the synthetic one thrown above) signs the user out.
      // Any other server error must never silently end a saved session.
      if (e.statusCode == 401) {
        await prefs.remove(_tokenPrefsKey);
        api.setToken(null);
      } else {
        isLoggedIn = true;
      }
    } catch (_) {
      // Network/timeout/offline — keep the saved session; access resumes
      // once connectivity is back instead of forcing a re-login.
      isLoggedIn = true;
    }
    sessionLoading = false;
    notifyListeners();
    if (isLoggedIn) {
      _registerPush();
    } else {
      PushService.instance.registerGuest();
    }
  }

  /// Registers this phone's FCM token so booking updates (confirmation,
  /// bus, hotel/room, room-mates, payment) arrive as push notifications.
  void _registerPush() {
    PushService.instance.register(
      (token) => api.post('/device-tokens', {
        'token': token,
        'platform':
            defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android',
        'locale': LocaleState.locale.value.languageCode,
      }),
    );
  }

  Future<void> _persistToken(String token) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_tokenPrefsKey, token);
    api.setToken(token);
    _registerPush();
  }

  Future<LoginOtpResult> sendLoginOtp(String phone) async {
    try {
      await api.post('/auth/login/send-otp', {'phone': phone});
      return const LoginOtpResult(success: true);
    } on ApiException catch (e) {
      if (e.data?['not_registered'] == true) {
        return const LoginOtpResult(success: false, notRegistered: true);
      }
      return LoginOtpResult(success: false, error: e.message);
    } catch (_) {
      return const LoginOtpResult(
          success: false,
          error: 'تعذّر الاتصال بالخادم، تحقق من الإنترنت وحاول مجددًا');
    }
  }

  Future<String?> verifyLoginOtp(String phone, String code) async {
    try {
      final res = await api
              .post('/auth/login/verify-otp', {'phone': phone, 'code': code})
          as Map<String, dynamic>;
      await _persistToken(res['token'] as String);
      _applyUserPayload(res['user'] as Map<String, dynamic>);
      isLoggedIn = true;
      notifyListeners();
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر الاتصال بالخادم، تحقق من الإنترنت وحاول مجددًا';
    }
  }

  Future<String?> sendRegisterOtp(
      {required String name, String? email, required String phone}) async {
    try {
      await api.post('/auth/register/send-otp', {
        'name': name,
        if (email != null && email.isNotEmpty) 'email': email,
        'phone': phone,
        'terms': true,
      });
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر الاتصال بالخادم، تحقق من الإنترنت وحاول مجددًا';
    }
  }

  Future<String?> verifyRegisterOtp(
      {required String name,
      String? email,
      required String phone,
      required String code}) async {
    try {
      final res = await api.post('/auth/register/verify-otp', {
        'name': name,
        if (email != null && email.isNotEmpty) 'email': email,
        'phone': phone,
        'code': code,
      }) as Map<String, dynamic>;
      await _persistToken(res['token'] as String);
      _applyUserPayload(res['user'] as Map<String, dynamic>);
      isLoggedIn = true;
      notifyListeners();
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر الاتصال بالخادم، تحقق من الإنترنت وحاول مجددًا';
    }
  }

  Future<String?> resendOtp(String phone, {String type = 'login'}) async {
    try {
      await api.post('/auth/resend-otp', {'phone': phone, 'type': type});
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر الاتصال بالخادم، تحقق من الإنترنت وحاول مجددًا';
    }
  }

  // ------- Trip browsing (real backend, public — no auth required) -------

  /// Fetches active Umrah trips, optionally scoped to a departure-market
  /// country (by ISO code, matching the local country picker) and/or trip
  /// type ('vip' | 'premium' | 'economy'). Returns an empty list on any
  /// failure rather than throwing, since browsing should degrade quietly.
  Future<List<ApiTrip>> fetchTrips(
      {String? countryCode,
      String? type,
      int? companyId,
      int? cityId,
      int? priorityCityId,
      String? leg,
      bool plainNames = false}) async {
    try {
      final res = await api.get('/umrah-trips', {
        // the server writes «بدون فندق ·» before the office name for older apps; this screen has its own label
        if (plainNames) 'plain_names': 1,
        // parts: one entry for the day bus and one for the evening bus (2026-12-25)
        if (leg != null) ...{'leg': leg, 'parts': 1},
        if (countryCode != null) 'country_code': countryCode,
        if (type != null) 'trip_type': type,
        if (companyId != null) 'company_id': companyId,
        // A specific departure city narrows within the country — omitted
        // entirely (not just null) means "every city in the country",
        // matching `departure_city` being genuinely absent server-side.
        if (cityId != null) 'departure_city': cityId,
        // Ranking only (not a filter): this city's trips first, then the
        // nearest. Without it the server uses the phone's IP location.
        if (priorityCityId != null) 'cities[]': priorityCityId,
        // No city chosen → the server ranks from the phone's GPS point.
        ...GpsLocation.query,
      }) as Map<String, dynamic>;
      return (res['trips'] as List<dynamic>)
          .map((t) => ApiTrip.fromJson(t as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  /// The mobile equivalent of the website's `/umrah/schedule` date-based
  /// search page — resolves a departure city the same way the server
  /// already does for [fetchTrips] (geo/country fallback) when [cityId]
  /// isn't given, and returns that day's real matching trips plus a
  /// real per-day price date-strip (not a placeholder).
  Future<ScheduleResult?> fetchSchedule({
    String? countryCode,
    int? cityId,
    DateTime? date,
    String? type,
  }) async {
    try {
      final res = await api.get('/umrah-trips/schedule', {
        if (countryCode != null) 'country_code': countryCode,
        if (cityId != null) 'city': cityId,
        if (date != null)
          'date':
              '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}',
        if (type != null) 'trip_type': type,
        'with_suggested': 1,
        ...GpsLocation.query,
      }) as Map<String, dynamic>;
      return ScheduleResult.fromJson(res);
    } catch (_) {
      return null;
    }
  }

  /// Real departure cities for a country — mirrors the *exact* query the
  /// website's own location picker uses (`AppServiceProvider`'s
  /// `$activeCitiesByCountry`: every active city in the country, featured
  /// first) instead of the old static `Country.cityKeys` catalog
  /// (hand-typed, capped at 1-2 per country) or a trip-existence filter
  /// (which undercounted just as badly — most active cities have no live
  /// trip departing from them yet, same as on the website).
  /// Which countries have offices (sent with the cities list). Keeps the last
  /// known list when the server can't be reached.
  void _readOpenCountries(Map<String, dynamic> res) {
    final codes = res['open_countries'];
    if (codes is List && codes.isNotEmpty) {
      CountryCatalog.openCodes.value = codes.map((c) => '$c').toSet();
    }
  }

  Future<void> fetchOpenCountries() async {
    try {
      _readOpenCountries(
          await api.get('/departure-cities') as Map<String, dynamic>);
    } catch (_) {}
  }

  Future<List<CityOption>> fetchDepartureCities(String countryCode) async {
    try {
      final res = await api.get('/departure-cities', {
        'country_code': countryCode,
      }) as Map<String, dynamic>;
      _readOpenCountries(res);
      return (res['cities'] as List<dynamic>)
          .map((c) => CityOption.fromJson(c as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<ApiTrip?> fetchTripDetail(int id, {String? leg, String? part}) async {
    try {
      final res = await api.get('/umrah-trips/$id', leg == null ? null : {'leg': leg, if (part != null) 'part': part}) as Map<String, dynamic>;
      return ApiTrip.fromJson(res);
    } catch (_) {
      return null;
    }
  }

  /// Lightweight company search for the "tag a company" picker in the post
  /// composer. Empty query returns the top companies (featured first) so
  /// the picker isn't blank before the user types anything.
  Future<List<ApiFeaturedCompany>> searchCompanies(String query) async {
    try {
      final res = await api.get('/companies', {
        if (query.isNotEmpty) 'search': query,
      }) as Map<String, dynamic>;
      return (res['companies'] as List<dynamic>)
          .map((c) => ApiFeaturedCompany.fromJson(c as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  /// An admin-managed page (privacy / terms / refund) as (title, HTML), in
  /// the app's language. Null when unavailable or empty — callers then fall
  /// back to the text built into the app.
  Future<({String title, String html})?> fetchContentPage(String type) async {
    try {
      final res = await api.get('/pages/$type') as Map<String, dynamic>;
      final html = (res['content'] as String?)?.trim() ?? '';
      if (html.replaceAll(RegExp(r'<[^>]*>'), '').trim().isEmpty) return null;
      return (title: res['title'] as String? ?? '', html: html);
    } catch (_) {
      return null;
    }
  }

  /// Admin → FAQs as (question, answer) pairs; empty on failure.
  Future<List<({String question, String answer})>> fetchFaqs() async {
    try {
      final res = await api.get('/faqs') as Map<String, dynamic>;
      return (res['faqs'] as List<dynamic>)
          .map((f) => (
                question: (f['question'] as String? ?? '').trim(),
                answer: (f['answer'] as String? ?? '').trim(),
              ))
          .where((f) => f.question.isNotEmpty)
          .toList();
    } catch (_) {
      return [];
    }
  }

  /// Support phone / email / WhatsApp from Admin → Settings
  /// (`/contact-info`); a missing or empty value comes back null.
  Future<({String? phone, String? email, String? whatsapp})>
      fetchContactInfo() async {
    try {
      final res = await api.get('/contact-info') as Map<String, dynamic>;
      String? v(String k) {
        final s = (res[k] as String?)?.trim();
        return (s == null || s.isEmpty) ? null : s;
      }

      return (phone: v('phone'), email: v('email'), whatsapp: v('whatsapp'));
    } catch (_) {
      return (phone: null, email: null, whatsapp: null);
    }
  }

  /// Companies the signed-in user has booked with, latest booking first
  /// (the `booked` list of `/companies`). Empty when signed out or on error.
  Future<List<ApiFeaturedCompany>> fetchBookedCompanies() async {
    try {
      final res = await api.get('/companies') as Map<String, dynamic>;
      return ((res['booked'] as List<dynamic>?) ?? const [])
          .map((c) => ApiFeaturedCompany.fromJson(c as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  /// «مكاتب العمرة» directory: all active offices in the selected country,
  /// optionally one city (based there or departing from there) and a name
  /// search. Null on failure so the screen can show a retry state.
  Future<({List<ApiDirectoryCompany> companies, List<ApiDirectoryCity> cities, int total, bool hasMore})?>
      fetchCompaniesDirectory({int? cityId, String search = '', int page = 1}) async {
    try {
      final country = CountryState.selected.value?.code;
      final res = await api.get('/companies-directory', {
        if (country != null) 'country': country,
        if (cityId != null) 'city_id': cityId,
        if (search.isNotEmpty) 'search': search,
        'page': page,
      }) as Map<String, dynamic>;
      return (
        companies: (res['companies'] as List<dynamic>)
            .map((c) => ApiDirectoryCompany.fromJson(c as Map<String, dynamic>))
            .toList(),
        cities: ((res['cities'] as List<dynamic>?) ?? const [])
            .map((c) => ApiDirectoryCity.fromJson(c as Map<String, dynamic>))
            .toList(),
        total: (res['total'] as num?)?.toInt() ?? 0,
        hasMore: res['has_more'] as bool? ?? false,
      );
    } catch (_) {
      return null;
    }
  }

  /// A provider company's public profile — powers the company profile page
  /// opened from a featured-company card or the provider scroller. Returns
  /// null on any failure (missing/inactive company, network error) so the
  /// screen can show a clean "not found" state instead of crashing.
  /// 2026-11-30: native hotel page (GET /hotels/{id}); null on any failure.
  Future<ApiHotelPage?> fetchHotelPage(int id) async {
    try {
      final res = await api.get('/hotels/$id') as Map<String, dynamic>;
      return ApiHotelPage.fromJson(res);
    } catch (_) {
      return null;
    }
  }

  Future<ApiCompany?> fetchCompany(int id) async {
    try {
      final res = await api.get('/companies/$id') as Map<String, dynamic>;
      return ApiCompany.fromJson(res);
    } catch (_) {
      return null;
    }
  }

  // ------- Timeline / لقطات feed (real backend; posts are public,
  // likes/comments/creation require auth) -------

  Future<(List<ApiFeaturedCompany>, List<ApiNearbyTrip>)>
      fetchTimelineHome() async {
    try {
      final country = CountryState.selected.value?.code;
      final res = await api.get(
              '/timeline/home', country == null ? null : {'country': country})
          as Map<String, dynamic>;
      final companies = (res['featured_companies'] as List<dynamic>)
          .map((c) => ApiFeaturedCompany.fromJson(c as Map<String, dynamic>))
          .toList();
      final trips = (res['nearby_trips'] as List<dynamic>)
          .map((t) => ApiNearbyTrip.fromJson(t as Map<String, dynamic>))
          .toList();
      return (companies, trips);
    } catch (_) {
      return (<ApiFeaturedCompany>[], <ApiNearbyTrip>[]);
    }
  }

  /// Returns (posts, hasMore) for the given page. Empty list + hasMore:false
  /// on any failure, so the feed just stops loading rather than erroring.
  Future<(List<ApiPost>, bool)> fetchTimelinePosts(int page) async {
    try {
      // The selected country lets the server rank same-day posts about local
      // companies (based in / departing from that country) higher.
      final country = CountryState.selected.value?.code;
      final res = await api.get('/timeline/posts', {
        'page': page,
        if (country != null) 'country': country,
      }) as Map<String, dynamic>;
      final posts = (res['posts'] as List<dynamic>)
          .map((p) => ApiPost.fromJson(p as Map<String, dynamic>))
          .toList();
      return (posts, res['has_more'] as bool? ?? false);
    } catch (_) {
      return (<ApiPost>[], false);
    }
  }

  /// Returns the new liked state, or null if the request failed.
  Future<bool?> toggleTimelineLike(int postId) async {
    try {
      final res = await api.post('/timeline/posts/$postId/like')
          as Map<String, dynamic>;
      return res['liked'] as bool?;
    } catch (_) {
      return null;
    }
  }

  Future<List<ApiPostComment>> fetchTimelineComments(int postId) async {
    try {
      final res = await api.get('/timeline/posts/$postId/comments')
          as Map<String, dynamic>;
      return (res['comments'] as List<dynamic>)
          .map((c) => ApiPostComment.fromJson(c as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<ApiPostComment?> addTimelineComment(int postId, String content) async {
    try {
      final res = await api
              .post('/timeline/posts/$postId/comments', {'content': content})
          as Map<String, dynamic>;
      return ApiPostComment.fromJson(res['comment'] as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  /// Creates a timeline post. [type] is one of text|photos|video|review.
  /// [imageBytes] is optional — one image, matching the mobile composer's
  /// current single-photo picker (video capture/upload isn't wired yet).
  /// Returns null on success, or a display-ready error message on failure.
  Future<String?> createTimelinePost({
    required String type,
    required String content,
    int? companyId,
    int? rating,
    List<int>? imageBytes,
    List<int>? videoBytes,
  }) async {
    try {
      await api.postMultipart(
        '/timeline/posts',
        {
          'type': type,
          'content': content,
          if (companyId != null) 'company_id': companyId,
          if (rating != null) 'rating': rating,
        },
        files: [
          if (imageBytes != null) MapEntry('media[]', imageBytes),
          if (videoBytes != null) MapEntry('media[]', videoBytes),
        ],
      );
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر الاتصال بالخادم، تحقق من الإنترنت وحاول مجددًا';
    }
  }

  // ------- Notifications (real backend, requires auth) -------

  Future<(List<ApiNotification>, int)> fetchNotifications() async {
    try {
      final res = await api.get('/notifications') as Map<String, dynamic>;
      final notifications = (res['data'] as List<dynamic>)
          .map((n) => ApiNotification.fromJson(n as Map<String, dynamic>))
          .toList();
      return (notifications, res['unread_count'] as int? ?? 0);
    } catch (_) {
      return (<ApiNotification>[], 0);
    }
  }

  /// تحديثات حجز واحد (تسكين، باص، دفع، تجمّعات الشركة) لصفحة العمرة.
  Future<List<ApiNotification>> fetchBookingUpdates(int bookingId) async {
    try {
      final res = await api.get('/notifications?booking_id=$bookingId')
          as Map<String, dynamic>;
      return (res['data'] as List<dynamic>)
          .map((n) => ApiNotification.fromJson(n as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<int> fetchUnreadNotificationsCount() async {
    try {
      final res =
          await api.get('/notifications/unread-count') as Map<String, dynamic>;
      return res['unread_count'] as int? ?? 0;
    } catch (_) {
      return 0;
    }
  }

  Future<void> markNotificationRead(int id) async {
    try {
      await api.post('/notifications/$id/read');
    } catch (_) {}
  }

  Future<void> markAllNotificationsRead() async {
    try {
      await api.post('/notifications/read-all');
    } catch (_) {}
  }

  // ------- Favorites (real backend, requires auth) -------

  Future<List<ApiTrip>> fetchFavorites() async {
    try {
      final res = await api.get('/favorites') as Map<String, dynamic>;
      return (res['trips'] as List<dynamic>)
          .map((t) => ApiTrip.fromJson(t as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  /// Toggles the favorite state of [tripId]. Returns the new state (true =
  /// now favorited), or null if the request failed — the caller should
  /// leave its own state unchanged in that case.
  Future<bool?> toggleFavorite(int tripId) async {
    try {
      final res = await api.post('/favorites/toggle', {
        'trip_type': 'umrah',
        'trip_id': tripId,
      }) as Map<String, dynamic>;
      return res['active'] as bool?;
    } catch (_) {
      return null;
    }
  }

  // ------- Comparisons (real backend, requires auth) -------

  Future<List<ApiTrip>> fetchComparisons() async {
    try {
      final res = await api.get('/comparisons') as Map<String, dynamic>;
      return (res['trips'] as List<dynamic>)
          .map((t) => ApiTrip.fromJson(t as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  /// Toggles [tripId] in/out of the comparison list. Returns the new state
  /// (true = now added), `'max_reached'` if the server's 3-item cap was hit
  /// (mirrors the website's own `ComparisonController::toggle()` exactly),
  /// or null on any other failure.
  Future<Object?> toggleComparison(int tripId) async {
    try {
      final res = await api.post('/comparisons/toggle', {
        'trip_type': 'umrah',
        'trip_id': tripId,
      }) as Map<String, dynamic>;
      return res['active'] as bool?;
    } on ApiException catch (e) {
      return e.data?['error'] == 'max_reached' ? 'max_reached' : null;
    } catch (_) {
      return null;
    }
  }

  // ------- Bookings/orders (real backend, requires auth) -------

  Future<List<ApiBooking>> fetchBookings() async {
    try {
      final res = await api.get('/bookings') as Map<String, dynamic>;
      return (res['bookings'] as List<dynamic>)
          .map((b) => ApiBooking.fromJson(b as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  /// «تمديد الإقامة»: asks the company to extend the booking by [days].
  /// Returns (error message or null, fresh extension payload).
  Future<(String?, Map<String, dynamic>?)> requestBookingExtension(int bookingId, int days) async {
    try {
      final res = await api.post('/bookings/$bookingId/extend', {'days': days}) as Map<String, dynamic>;
      return (null, res['extension'] as Map<String, dynamic>?);
    } on ApiException catch (e) {
      return (e.message, null);
    } catch (_) {
      return ('تعذّر الاتصال بالخادم، تحقق من الإنترنت وحاول مجددًا', null);
    }
  }

  /// office-commission-20261204: bookings waiting for «هل تم الحجز مع المكتب؟».
  Future<List<Map<String, dynamic>>> fetchOfficeChecks() async {
    if (!isLoggedIn) return const [];
    try {
      final res = await api.get('/office-checks') as Map<String, dynamic>;
      return ((res['items'] as List?) ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    } catch (_) {
      return const [];
    }
  }

  /// Returns the server's message (or null on failure).
  Future<String?> answerOfficeCheck(int bookingId, bool yes) async {
    try {
      final res = await api.post('/office-checks/$bookingId', {'answer': yes ? 'yes' : 'no'}) as Map<String, dynamic>;
      return res['message'] as String?;
    } catch (_) {
      return null;
    }
  }

  // contact-transfer-20261211: «هل تواصل معك المكتب؟» (10 min after booking).
  Future<List<Map<String, dynamic>>> fetchContactChecks() async {
    if (!isLoggedIn) return const [];
    try {
      final res = await api.get('/contact-checks') as Map<String, dynamic>;
      return ((res['items'] as List?) ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<String?> answerContactCheck(int bookingId, bool yes) async {
    try {
      final res = await api.post('/contact-checks/$bookingId', {'answer': yes ? 'yes' : 'no'}) as Map<String, dynamic>;
      return res['message'] as String?;
    } catch (_) {
      return null;
    }
  }

  Future<ApiBooking?> fetchBookingDetail(int id) async {
    try {
      final res = await api.get('/bookings/$id') as Map<String, dynamic>;
      return ApiBooking.fromJson(res);
    } catch (_) {
      return null;
    }
  }

  /// "تتبع الرحلة" stages for one booking — same payload as the website's
  /// /bookings/{id}/track page.
  Future<ApiTracking?> fetchTracking(int id) async {
    try {
      final res =
          await api.get('/bookings/$id/tracking') as Map<String, dynamic>;
      return ApiTracking.fromJson(res);
    } catch (_) {
      return null;
    }
  }

  /// Saves the travelers' names + documents on the tracking screen (after
  /// payment). Returns null on success, or a display-ready error message.
  Future<String?> saveTravelers(
      int bookingId, List<ApiBookingTraveler> travelers) async {
    try {
      await api.post('/bookings/$bookingId/travelers', {
        'travelers': travelers.map((t) => t.toJson()).toList(),
      });
      return null;
    } on ApiException catch (e) {
      final first = e.errors?.values
          .expand((v) => v is List ? v : [v])
          .map((v) => '$v')
          .firstWhere((v) => v.isNotEmpty, orElse: () => '');
      return (first != null && first.isNotEmpty) ? first : e.message;
    } catch (_) {
      return 'تعذّر الاتصال بالخادم، تحقق من الإنترنت وحاول مجددًا';
    }
  }

  /// Creates a booking for [tripId]. Returns the new booking's id + payment
  /// option on success, or a display-ready error message (in Arabic, from
  /// the backend) on failure.
  Future<BookingCreateResult> createBooking({
    required int tripId,
    required int personsCount,
    required String countryCode,
    List<ApiBookingTraveler> travelers = const [],
    required String tripDateId,
    String? notes,
    String? contactName,
    String? contactPhone,
    bool privateRoom = false,
    int extraRooms = 0,
    int? rooms,
    bool payAtBus = false,
    bool viaWhatsapp = false,
    bool viaChat = false,
    String? leg,
    String? part,
    String? returnSlot,
    int? beds,
    num? shownTotal,
  }) async {
    try {
      final res = await api.post('/bookings', {
        if (shownTotal != null) 'shown_total': shownTotal,
        if (leg != null) 'leg': leg,
        if (leg != null && part != null) 'part': part,
        if (leg != null && returnSlot != null) 'return_slot': returnSlot,
        if (beds != null) 'beds': beds,
        if (payAtBus) 'pay_method': 'on_bus',
        if (viaWhatsapp) 'via_whatsapp': true,
        if (viaChat) 'via_chat': true,
        if (extraRooms > 0) 'extra_rooms': extraRooms,
        if (privateRoom && rooms != null) 'rooms': rooms,
        'trip_id': tripId,
        'persons_count': personsCount,
        'country_code': countryCode,
        // Private room (2+ persons) → the trip's family price; otherwise the
        // server charges the per-person price × persons.
        'private_room': privateRoom, // rooms-20261204: 1 person too (server checks private_room_price)
        // 2026-11-12: travelers are entered after payment (tracking screen).
        if (travelers.isNotEmpty)
          'travelers': travelers.map((t) => t.toJson()).toList(),
        if (contactName != null && contactName.isNotEmpty)
          'contact_name': contactName,
        if (contactPhone != null && contactPhone.isNotEmpty)
          'contact_phone': contactPhone,
        'trip_date_id': tripDateId,
        if (notes != null && notes.isNotEmpty) 'notes': notes,
      }) as Map<String, dynamic>;
      booked.value++;
      return BookingCreateResult(
        bookingId: res['booking_id'] as int?,
        paymentOption: res['payment_option'] as String?,
        ref: res['ref'] as String?,
        whatsappNumber: res['whatsapp_number'] as String?,
        tripUrl: res['trip_url'] as String?,
      );
    } on ApiException catch (e) {
      if (e.statusCode == 401) {
        // Saved token expired/revoked — drop it so the login sheet can
        // issue a fresh one and the booking can be retried.
        final prefs = await SharedPreferences.getInstance();
        await prefs.remove(_tokenPrefsKey);
        api.setToken(null);
        _clearSession();
        notifyListeners();
        return BookingCreateResult(error: e.message, unauthorized: true);
      }
      return BookingCreateResult(error: e.message);
    } catch (_) {
      return const BookingCreateResult(
          error: 'تعذّر الاتصال بالخادم، تحقق من الإنترنت وحاول مجددًا');
    }
  }

  /// Cancels a still-pending, still-unpaid booking — mirrors the website's
  /// `BookingController::cancel()` rule exactly (see `Api\BookingController
  /// ::cancel()`): once a booking is confirmed or paid, only an admin can
  /// cancel it, and the backend rejects the request accordingly. Returns
  /// null on success, or a display-ready error message on failure.
  Future<String?> cancelBooking(int bookingId) async {
    try {
      await api.post('/bookings/$bookingId/cancel');
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر الاتصال بالخادم، تحقق من الإنترنت وحاول مجددًا';
    }
  }

  /// Starts a NeoLeap payment for an already-created booking — returns the
  /// Bank-Hosted payment page URL to load in [NeoLeapPaymentScreen], or a
  /// display-ready error message. Safe to call again for the same booking
  /// (the backend reuses the in-flight/pending payment attempt rather than
  /// double-charging — see `PaymentController::initiate`).
  ///
  /// [method] is one of the [fetchPayOptions] methods; it sets the surcharge.
  Future<PaymentInitiateResult> initiatePayment(int bookingId,
      {required String method}) async {
    try {
      final res =
          await api.post('/bookings/$bookingId/pay',
              {'payment_method': method}) as Map<String, dynamic>;
      return PaymentInitiateResult(paymentUrl: res['payment_url'] as String?);
    } on ApiException catch (e) {
      return PaymentInitiateResult(error: e.message);
    } catch (_) {
      return const PaymentInitiateResult(
          error: 'تعذّر الاتصال بالخادم، تحقق من الإنترنت وحاول مجددًا');
    }
  }

  /// Payment methods and totals for a booking (`GET /bookings/{id}/pay/options`).
  Future<PayOptions> fetchPayOptions(int bookingId) async {
    try {
      final res = await api.get('/bookings/$bookingId/pay/options')
          as Map<String, dynamic>;
      return PayOptions(
        currency: '${res['currency'] ?? 'SAR'}',
        items: [
          for (final o in res['options'] as List<dynamic>)
            PayOption(
              method: '${o['method']}',
              feePercent: (o['fee_percent'] as num?)?.toDouble() ?? 0,
              total: '${o['total']}',
            ),
        ],
      );
    } on ApiException catch (e) {
      return PayOptions(error: e.message);
    } catch (_) {
      return const PayOptions(
          error: 'تعذّر الاتصال بالخادم، تحقق من الإنترنت وحاول مجددًا');
    }
  }

  /// Asks the server to confirm a booking's payment directly with Paymob
  /// (`POST /bookings/{id}/payment/verify`) — the native SDK never returns
  /// through the website, so this records the payment without waiting for
  /// the webhook. True once the booking is paid, false if not (yet), null
  /// on a network/API error.
  Future<bool?> verifyPayment(int bookingId) async {
    try {
      final res = await api.post('/bookings/$bookingId/payment/verify')
          as Map<String, dynamic>;
      return res['paid'] == true;
    } catch (_) {
      return null;
    }
  }

  /// Previews the payment plan (full / commission / unconfirmed) for a trip
  /// before the customer actually submits a booking — the payment path
  /// itself is always server-derived from the customer's country, never
  /// chosen client-side. Returns null on any failure (network/API error);
  /// the booking sheet shows a retry state in that case.
  Future<BookingQuote?> getBookingQuote({
    required int tripId,
    required int personsCount,
    required String countryCode,
    bool privateRoom = false,
    int? rooms,
    String? leg,
    String? date,
  }) async {
    try {
      final res = await api.get('/umrah-trips/$tripId/booking-quote', {
        if (date != null) 'date': date, // the day decides the Ramadan price
        if (leg != null) 'leg': leg,
        'persons_count': personsCount,
        'country_code': countryCode,
        // rooms-20261204: one person may book a private room too (private_room_price).
        if (privateRoom) 'private_room': 1,
        if (privateRoom && rooms != null) 'rooms': rooms,
      }) as Map<String, dynamic>;
      return BookingQuote.fromJson(res);
    } catch (_) {
      return null;
    }
  }

  /// Updates the user's name/email via PUT /me. Returns null on success, or
  /// a display-ready error message on failure. Phone isn't included — the
  /// backend requires OTP re-verification to change it (see the web's
  /// phoneSendOtp/phoneVerifyOtp flow), which this doesn't attempt.
  Future<String?> updateProfile({required String name, String? email}) async {
    try {
      final res = await api.put('/me', {
        'name': name,
        if (email != null && email.isNotEmpty) 'email': email,
      }) as Map<String, dynamic>;
      final user = res['user'] as Map<String, dynamic>;
      userName = user['name'] as String? ?? userName;
      userEmail = user['email'] as String?;
      notifyListeners();
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر الاتصال بالخادم، تحقق من الإنترنت وحاول مجددًا';
    }
  }

  /// Submits the "تواصل معنا" contact-us message form. Returns null on
  /// success, or a display-ready error message on failure.
  Future<String?> submitContactMessage({
    required String subject,
    required String message,
  }) async {
    try {
      await api.post('/contact', {
        'name': userName,
        if (userEmail != null && userEmail!.isNotEmpty) 'email': userEmail,
        if (userPhone != null && userPhone!.isNotEmpty) 'phone': userPhone,
        'subject': subject,
        'message': message,
      });
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر الاتصال بالخادم، تحقق من الإنترنت وحاول مجددًا';
    }
  }

  /// "صمّم عمرتك" options from Admin → خيارات صمّم عمرتك, by group
  /// (hotel_pref / transport / extra / room_type). Null on failure.
  Future<Map<String, List<DesignOption>>?> fetchDesignOptions() async {
    try {
      final res =
          await api.get('/design-umrah/options') as Map<String, dynamic>;
      return {
        for (final e in res.entries)
          e.key: [
            for (final o in (e.value as List<dynamic>))
              DesignOption(
                value: o['value'] as String? ?? '',
                label: o['label'] as String? ?? '',
                description: o['description'] as String?,
                icon: o['icon'] as String?,
              ),
          ],
      };
    } catch (_) {
      return null;
    }
  }

  /// The signed-in customer's "صمّم عمرتك" requests with their admin-set
  /// status, newest first. Null on failure (so the screen can tell an
  /// error apart from "no requests").
  Future<List<UmrahDesignRequest>?> fetchDesignRequests() async {
    try {
      final res = await api.get('/design-umrah/mine') as Map<String, dynamic>;
      return [
        for (final r in (res['data'] as List<dynamic>))
          UmrahDesignRequest.fromJson(r as Map<String, dynamic>),
      ];
    } catch (_) {
      return null;
    }
  }

  /// Submits the "صمم رحلتك" custom-trip design request. Returns null on
  /// success, or a display-ready error message on failure. Mirrors
  /// createBooking's error-handling shape.
  Future<String?> submitDesignRequest({
    required String startCity,
    required int daysInMakkah,
    required int daysInMadinah,
    String? hotelStarsMakkah,
    String? hotelStarsMadinah,
    List<String>? hotelPrefs,
    List<String>? transport,
    String? departureCountry,
    String? departureCity,
    String? flightType,
    String? flightClass,
    String? travelDate, // yyyy-MM-dd
    bool flexDates = false,
    required int adults,
    int children = 0,
    int infants = 0,
    List<String>? extras,
    required String contactName,
    required String contactPhone,
    String? contactEmail,
    String? roomType,
    String? specialRequests,
  }) async {
    bool has(String? v) => v != null && v.trim().isNotEmpty;
    try {
      // Same fields as the website form (StoreDesignUmrahRequest).
      await api.post('/design-umrah', {
        'start_city': startCity,
        'days_in_makkah': daysInMakkah,
        'days_in_madinah': daysInMadinah,
        if (has(hotelStarsMakkah)) 'hotel_stars_makkah': hotelStarsMakkah,
        if (has(hotelStarsMadinah)) 'hotel_stars_madinah': hotelStarsMadinah,
        if (hotelPrefs != null && hotelPrefs.isNotEmpty)
          'hotel_prefs': hotelPrefs,
        if (transport != null && transport.isNotEmpty) 'transport': transport,
        if (has(departureCountry)) 'departure_country': departureCountry,
        if (has(departureCity)) 'departure_city': departureCity,
        if (has(flightType)) 'flight_type': flightType,
        if (has(flightClass)) 'flight_class': flightClass,
        if (has(travelDate)) 'travel_date': travelDate,
        'flex_dates': flexDates ? 1 : 0,
        'adults': adults,
        'children': children,
        'infants': infants,
        if (extras != null && extras.isNotEmpty) 'extras': extras,
        'contact_name': contactName,
        'contact_phone': contactPhone,
        if (has(contactEmail)) 'contact_email': contactEmail,
        if (has(roomType)) 'room_type': roomType,
        if (has(specialRequests)) 'special_requests': specialRequests,
      });
      return null;
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر الاتصال بالخادم، تحقق من الإنترنت وحاول مجددًا';
    }
  }

  /// 2026-11-30 «صمّم عمرتك»: ready packages close to the design (same
  /// travel mode, same/nearby city, ±2 days, ±7 days around the date).
  /// Empty list on any failure — the request is then sent as before.
  Future<List<DesignMatch>> fetchDesignMatches(Map<String, String> criteria) async {
    try {
      final res = await api.get('/design-umrah/matches', criteria) as Map<String, dynamic>;
      return [
        for (final t in (res['trips'] as List<dynamic>? ?? const []))
          if (t is Map<String, dynamic>)
            DesignMatch(
              ApiTrip.fromJson(t),
              ((t['match'] as Map<String, dynamic>?)?['reasons'] as List<dynamic>? ?? const [])
                  .map((e) => '$e')
                  .toList(),
            ),
      ];
    } catch (_) {
      return const [];
    }
  }

  /// The customer took a suggested package instead of sending the request.
  Future<void> recordDesignPick(int tripId, Map<String, String> criteria) async {
    try {
      await api.post('/design-umrah/matches/picked',
          {'trip_id': tripId, 'source': 'app', 'criteria': criteria});
    } catch (_) {}
  }

  /// Deletes the account on the server ("حذف الحساب" — store requirement),
  /// then clears the local session. Returns null on success, else a message.
  Future<String?> deleteAccount() async {
    try {
      await api.delete('/me');
    } on ApiException catch (e) {
      return e.message;
    } catch (_) {
      return 'تعذّر الاتصال بالخادم، تحقق من الإنترنت وحاول مجددًا';
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_tokenPrefsKey);
    api.setToken(null);
    _clearSession();
    notifyListeners();
    return null;
  }

  Future<void> logout() async {
    await PushService.instance
        .unregister((token) => api.delete('/device-tokens', {'token': token}));
    try {
      await api.post('/logout');
    } catch (_) {
      // Ignore server-side failures — the local session is cleared regardless.
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_tokenPrefsKey);
    api.setToken(null);
    _clearSession();
    notifyListeners();
  }
}
