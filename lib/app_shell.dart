import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'screens/umrah/umrah_screen.dart';
import 'screens/umrah_results/umrah_results_screen.dart';
import 'screens/assistant/assistant_screen.dart';
import 'screens/design/design_hub_screen.dart';
import 'screens/more/bookings_tab.dart';
import 'screens/transport/transport_screen.dart';
import 'screens/more/more_screen.dart';
import 'widgets/bottom_nav_bar.dart';
import 'widgets/chat_fab.dart';
import 'data/country_catalog.dart';
import 'services/assistant_service.dart';
import 'services/location_service.dart';
import 'state/country_state.dart';
import 'state/nav_state.dart';
import 'widgets/country_picker_sheet.dart';
import 'package:provider/provider.dart';
import 'state/app_state.dart';
import 'widgets/office_check_dialog.dart';

/// Mirrors the `<nav class="bnav">` + the 4 top-level `.pg` pages it
/// switches between (umrah / design / photos / more).
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  /// Saudi users land on the search screen, everyone else on home — once
  /// per app launch (AppShell is re-created on every language switch).
  static bool _launchTabChosen = false;

  /// Set once the user picks a tab, so a slow country lookup never yanks
  /// them off a tab they chose.
  bool _userPickedTab = false;

  /// Tabs are built only once first visited. They all used to be built at
  /// launch inside the IndexedStack, so the photos feed downloaded and
  /// decoded its videos and full-size images while the user was elsewhere.
  final Set<int> _builtTabs = {};

  void _goToTab(int i) {
    _userPickedTab = true;
    if (i == 1 && AppBottomNavBar.showsAssistant) {
      // «رفيق»: a full page over the bar, so the keyboard and the message box have the room
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AssistantScreen()));
      return;
    }
    NavState.tab.value = i;
    // صمم عمرتك opens for guests too; the hub's buttons ask for login when
    // they start designing (see design_hub_screen.dart _openForUser).
  }

  /// Opens the search tab on launch when the country is Saudi Arabia. The
  /// country is only known after [_detectCountry], so the app starts on home
  /// and switches if the user is still there untouched.
  void _chooseLaunchTab() {
    if (_launchTabChosen) return;
    _launchTabChosen = true;
    if (!mounted || _userPickedTab || NavState.tab.value != 0) return;
    if (CountryState.selected.value?.code == 'SA') {
      NavState.tab.value = NavState.searchTab;
    }
  }

  // office-commission-20261204: «هل تم الحجز مع المكتب؟» popup once the user is signed in.
  AppState? _appState;
  void _maybeAskOfficeChecks() {
    if (!mounted || _appState?.isLoggedIn != true) return;
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted) askPendingOfficeChecks(context);
    });
  }

  /// Whether the assistant is open for this user, with suggestions for their country and city.
  bool? _askedLoggedIn;
  Timer? _assistantTimer;
  void _onLogin() {
    if (_appState?.sessionLoading != false || _askedLoggedIn == _appState?.isLoggedIn) return;
    _askedLoggedIn = _appState?.isLoggedIn;
    _loadAssistant();
  }

  void _loadAssistant() {
    // country and city change together: one request for both
    _assistantTimer?.cancel();
    _assistantTimer = Timer(const Duration(milliseconds: 400), () {
      final app = _appState;
      if (mounted && app != null && !app.sessionLoading) AssistantService.refresh(app);
    });
  }

  @override
  void dispose() {
    _assistantTimer?.cancel();
    _appState?.removeListener(_maybeAskOfficeChecks);
    _appState?.removeListener(_onLogin);
    CountryState.selected.removeListener(_loadAssistant);
    CountryState.selectedCityId.removeListener(_loadAssistant);
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _appState = context.read<AppState>()..addListener(_maybeAskOfficeChecks);
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeAskOfficeChecks());
    _appState!.addListener(_onLogin);
    CountryState.selected.addListener(_loadAssistant);
    CountryState.selectedCityId.addListener(_loadAssistant);
    _onLogin();
    NavState.tab.value = 0;
    // AppShell is re-created (via a locale-keyed `home:` in main.dart) on
    // every language switch, but CountryState itself is app-lifetime static
    // state — `detecting` only stays true before the very first detection
    // attempt ever runs, so this guard prevents re-hitting the geolocation
    // API on every subsequent language change.
    if (CountryState.detecting.value) {
      _detectCountry().whenComplete(_chooseLaunchTab);
    } else {
      _launchTabChosen = true;
    }
  }

  static const _countryKey = 'selected_country_code';
  static const _openCountriesKey = 'open_country_codes';
  static const _cityIdKey = 'selected_city_id';
  static const _cityNameKey = 'selected_city_name';

  /// Startup used to wait on an IP-geolocation lookup (ipwho.is, up to 5s)
  /// before a single trip could load — on every launch. The country/city
  /// is now remembered, so a returning user's trips start loading at once.
  Future<void> _detectCountry() async {
    // Ask for the phone's location once (city-level) for nearest-city ranking.
    GpsLocation.start();
    SharedPreferences? prefs;
    final openList = context.read<AppState>().fetchOpenCountries();
    try {
      prefs = await SharedPreferences.getInstance();
      final known = prefs.getStringList(_openCountriesKey);
      if (known != null && known.isNotEmpty) {
        CountryCatalog.openCodes.value = known.toSet();
      }
      final p = prefs;
      openList.then((_) => p.setStringList(
          _openCountriesKey, CountryCatalog.openCodes.value.toList()));
      final saved = prefs.getString(_countryKey);
      final savedCountry = saved == null ? null : CountryCatalog.byCode(saved);
      // A country without offices is asked again (once the live list is in).
      if (savedCountry != null && !CountryCatalog.isOpen(savedCountry)) await openList;
      if (savedCountry != null && CountryCatalog.isOpen(savedCountry)) {
        CountryState.selected.value = savedCountry;
        CountryState.selectedCityId.value = prefs.getInt(_cityIdKey);
        CountryState.selectedCityName.value = prefs.getString(_cityNameKey);
        CountryState.detecting.value = false;
        _rememberSelection(prefs);
        return;
      }
    } catch (_) {}
    final result = await LocationService.detect();
    final found = result.countryCode == null
        ? null
        : CountryCatalog.byCode(result.countryCode!);
    if (found != null && !CountryCatalog.isOpen(found)) await openList;
    final country = CountryCatalog.isOpen(found) ? found : null;
    CountryState.selected.value =
        country; // stays null if unresolved/unmatched — no silent default
    // City is deliberately left unset here (meaning "every city in the
    // country") rather than guessed — the geo API's free-text city name
    // (e.g. "Riyadh") can't be reliably matched against the real backend
    // city catalog's already-localized names (e.g. "الرياض") without
    // false positives, and an unset city is itself a perfectly good
    // default now that it actually means "no narrowing", not "broken".
    CountryState.detecting.value = false;
    if (prefs != null) _rememberSelection(prefs);
    if (country == null && mounted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) openCountryPickerSheet(context);
      });
    }
  }

  /// Saves the country/city whenever it changes (auto-detected or picked).
  static void _rememberSelection(SharedPreferences prefs) {
    void save() {
      final c = CountryState.selected.value;
      if (c == null) return;
      prefs.setString(_countryKey, c.code);
      final cityId = CountryState.selectedCityId.value;
      if (cityId == null) {
        prefs.remove(_cityIdKey);
        prefs.remove(_cityNameKey);
      } else {
        prefs.setInt(_cityIdKey, cityId);
        final name = CountryState.selectedCityName.value;
        if (name != null) prefs.setString(_cityNameKey, name);
      }
    }

    save();
    CountryState.selected.addListener(save);
    CountryState.selectedCityId.addListener(save);
    CountryState.selectedCityName.addListener(save);
  }

  // The third tab depends on the country and on whether «رفيق» is open.
  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: Listenable.merge([CountryState.selected, AssistantService.start]),
      builder: (context, _) => _shell(context));

  Widget _shell(BuildContext context) {
    final screens = [
      const UmrahScreen(),
      const BookingsTab(), // 2026-11-28: was DesignHubScreen
      if (!AppBottomNavBar.inEgypt)
        const TransportScreen()
      else
        const DesignHubScreen(), // 2026-12-04: «نقل فقط» (was PhotosScreen, now in «المزيد»)
      const MoreScreen(),
      const UmrahResultsScreen(), // NavState.searchTab
    ];
    return ValueListenableBuilder<int>(
      valueListenable: NavState.tab,
      builder: (context, index, _) {
        _builtTabs.add(index);
        // Back on any tab other than the first goes to the first tab
        // instead of closing the app.
        return PopScope(
          canPop: index == 0,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _goToTab(0);
          },
          // Not Scaffold.bottomNavigationBar: the search circle rises above
          // the bar, and only a widget whose own bounds cover it can take
          // taps there. So the nav is laid over the page in a Stack; the
          // page ends at the white bar, under the nav's transparent strip.
          child: Scaffold(
            body: Builder(builder: (bodyContext) {
              // Hidden while the keyboard is up, like a bottomNavigationBar.
              // Read above the Scaffold: it zeroes viewInsets for its body.
              final keyboardUp = MediaQuery.viewInsetsOf(context).bottom > 0;
              final pages = IndexedStack(index: index, children: [
                for (var i = 0; i < screens.length; i++)
                  _builtTabs.contains(i) ? screens[i] : const SizedBox.shrink(),
              ]);
              // Same tree either way, so the tabs keep their state.
              final barSpace = keyboardUp
                  ? 0.0
                  : AppBottomNavBar.barHeight +
                      AppBottomNavBar.bottomInset(bodyContext);
              return Stack(children: [
                Positioned.fill(
                  bottom: barSpace,
                  child: MediaQuery.removePadding(
                      context: bodyContext,
                      removeBottom: !keyboardUp,
                      child: pages),
                ),
                // chat-fab-20261225: bottom-left in every language, over the bar.
                Positioned(
                  left: 14,
                  bottom: barSpace + 14,
                  child: Offstage(offstage: keyboardUp, child: ChatFab(tab: index)),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Offstage(
                    offstage: keyboardUp,
                    child: AppBottomNavBar(
                      currentIndex: index,
                      searchActive: index == NavState.searchTab,
                      onTap: _goToTab,
                      onSearchTap: () {
                        _userPickedTab = true;
                        NavState.openSearch();
                      },
                    ),
                  ),
                ),
              ]);
            }),
          ),
        );
      },
    );
  }
}
