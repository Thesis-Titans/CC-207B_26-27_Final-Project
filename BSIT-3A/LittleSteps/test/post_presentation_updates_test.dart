import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:littlesteps/models/activity.dart';
import 'package:littlesteps/models/auth_user.dart';
import 'package:littlesteps/models/child.dart';
import 'package:littlesteps/models/plan.dart';
import 'package:littlesteps/models/weather.dart';
import 'package:littlesteps/screens/ai/ai_suggestions_screen.dart';
import 'package:littlesteps/screens/ai/widgets/ai_idea_form_card.dart';
import 'package:littlesteps/screens/today/today_screen.dart';
import 'package:littlesteps/screens/today/widgets/today_sections.dart';
import 'package:littlesteps/services/ai_service.dart';
import 'package:littlesteps/services/api_client.dart';
import 'package:littlesteps/services/auth_service.dart';
import 'package:littlesteps/services/auth_session_state.dart';
import 'package:littlesteps/services/books_service.dart';
import 'package:littlesteps/services/catalog_service.dart';
import 'package:littlesteps/services/local_cache.dart';
import 'package:littlesteps/services/local_persistence.dart';
import 'package:littlesteps/services/plan_service.dart';
import 'package:littlesteps/theme/app_theme.dart';
import 'package:littlesteps/theme/app_tokens.dart';
import 'package:littlesteps/utils/domain_labels.dart';
import 'package:littlesteps/widgets/auth_scope.dart';

class _StubAuthService implements AuthService {
  @override
  Future<AuthUser> signInWithEmailAndPassword({
    required String email,
    required String password,
  }) async => AuthUser(id: 'u1', email: email, idToken: 'tok');

  @override
  Future<AuthUser> signUpWithEmailAndPassword({
    required String email,
    required String password,
  }) async => AuthUser(id: 'u1', email: email, idToken: 'tok');

  @override
  Future<AuthUser> refreshToken(String refreshToken) async =>
      const AuthUser(id: 'u1', email: 'a@b.com', idToken: 'tok2');

  @override
  Future<void> sendPasswordResetEmail(String email) async {}

  @override
  Future<void> signOut() async {}
}

void main() {
  group('Bidirectional weather override UX', () {
    testWidgets(
      'shows inline caution note for moderate rain when outdoor is chosen',
      (tester) async {
        final controller = TextEditingController();
        addTearDown(controller.dispose);
        var selectedSetting = PlaySetting.outdoor;

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: SingleChildScrollView(
                child: StatefulBuilder(
                  builder: (context, setState) => AiIdeaFormCard(
                    timeOptions: const [10, 15],
                    selectedTimeMinutes: 15,
                    selectedSetting: selectedSetting,
                    selectedAgeBand: '12-23m',
                    selectedLanguage: 'en',
                    materialsController: controller,
                    weatherHint: const WeatherHint(
                      condition: 'rain',
                      rainChance: 70,
                      heatFlag: false,
                      suggestedSetting: PlaySetting.indoor,
                      hint: 'Rain likely this afternoon · Indoor ideas',
                      attribution: 'Weather data by Open-Meteo.com',
                      advisoryLevel: WeatherHint.advisoryCaution,
                      advisoryReason: WeatherHint.reasonRain,
                    ),
                    weatherCityLabel: 'Iloilo City',
                    onTimeChanged: (_) {},
                    onSettingChanged: (val) =>
                        setState(() => selectedSetting = val),
                    onAgeBandChanged: (_) {},
                    onLanguageChanged: (_) {},
                    onSubmit: () {},
                  ),
                ),
              ),
            ),
          ),
        );

        expect(
          find.textContaining('Rain is expected in Iloilo City'),
          findsOneWidget,
        );
        await tester.tap(find.text('Use indoor ideas instead'));
        await tester.pumpAndSettle();
        expect(selectedSetting, PlaySetting.indoor);
      },
    );

    testWidgets(
      'shows calm informational hint when indoor is chosen on pleasant outdoor weather',
      (tester) async {
        final controller = TextEditingController();
        addTearDown(controller.dispose);
        var selectedSetting = PlaySetting.indoor;

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: SingleChildScrollView(
                child: StatefulBuilder(
                  builder: (context, setState) => AiIdeaFormCard(
                    timeOptions: const [10, 15],
                    selectedTimeMinutes: 15,
                    selectedSetting: selectedSetting,
                    selectedAgeBand: '12-23m',
                    selectedLanguage: 'en',
                    materialsController: controller,
                    weatherHint: const WeatherHint(
                      condition: 'clear',
                      rainChance: 5,
                      heatFlag: false,
                      suggestedSetting: PlaySetting.outdoor,
                      hint: 'Good weather for outdoor play · Outdoor ideas',
                      attribution: 'Weather data by Open-Meteo.com',
                      advisoryLevel: WeatherHint.advisoryNone,
                      advisoryReason: WeatherHint.reasonNone,
                    ),
                    weatherCityLabel: 'Cebu City',
                    onTimeChanged: (_) {},
                    onSettingChanged: (val) =>
                        setState(() => selectedSetting = val),
                    onAgeBandChanged: (_) {},
                    onLanguageChanged: (_) {},
                    onSubmit: () {},
                  ),
                ),
              ),
            ),
          ),
        );

        expect(
          find.textContaining('Weather in Cebu City looks pleasant'),
          findsOneWidget,
        );
        await tester.tap(find.text('Switch to outdoor ideas'));
        await tester.pumpAndSettle();
        expect(selectedSetting, PlaySetting.outdoor);
      },
    );

    testWidgets(
      'prompts confirmation dialog on severe thunderstorm override and switches to indoor',
      (tester) async {
        String? sentSetting;
        final mockClient = MockClient((request) async {
          if (request.url.path == '/api/v1/catalog/weather') {
            return http.Response(
              jsonEncode({
                'condition': 'thunderstorm',
                'rainChance': 90,
                'heatFlag': false,
                'advisoryLevel': 'warning',
                'advisoryReason': 'thunderstorm',
                'suggestedSetting': 'indoor',
                'hint': 'Stormy weather ahead · Indoor play advised',
                'provenance': {
                  'source': 'Open-Meteo',
                  'attribution': 'Weather data by Open-Meteo.com',
                  'license': 'CC BY 4.0',
                },
              }),
              200,
            );
          }
          if (request.url.path == '/api/v1/ai/recommendations') {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            sentSetting = body['setting'] as String?;
            return http.Response(
              jsonEncode({
                'source': 'catalog_fallback',
                'tier': 3,
                'suggestions': [],
              }),
              200,
            );
          }
          return http.Response(jsonEncode({'items': []}), 200);
        });

        final apiClient = ApiClient(
          baseUrl: 'http://test',
          httpClient: mockClient,
        );
        final session = AuthSessionState(authService: _StubAuthService());

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: AuthScope(
              sessionState: session,
              apiClient: apiClient,
              child: AiSuggestionsScreen(
                initialSetting: PlaySetting.outdoor,
                aiService: AiService(apiClient: apiClient),
                catalogService: CatalogService(apiClient: apiClient),
                planService: PlanService(apiClient: apiClient),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final submitFinder = find.text('Find play ideas');
        await tester.ensureVisible(submitFinder);
        await tester.tap(submitFinder);
        await tester.pumpAndSettle();

        expect(find.textContaining('Thunderstorm alert'), findsOneWidget);
        await tester.tap(find.text('Switch to indoor ideas'));
        await tester.pumpAndSettle();

        expect(sentSetting, PlaySetting.indoor);
      },
    );
  });

  group('BooksService age-scoped search', () {
    test('passes ageBand and parses filteredNotice', () async {
      Uri? capturedUri;
      final apiClient = ApiClient(
        baseUrl: 'http://test',
        httpClient: MockClient((request) async {
          capturedUri = request.url;
          return http.Response(
            jsonEncode({
              'subject': 'search:Fifty shades of grey',
              'totalCount': 0,
              'books': [],
              'filteredNotice': "Storybooks search is limited to children's books for ages 0 to 5.",
              'provenance': {'source': 'Open Library (Internet Archive)'},
            }),
            200,
          );
        }),
      );

      final service = BooksService(apiClient: apiClient);
      final result = await service.searchBooksWithMeta(
        'Fifty shades of grey',
        limit: 10,
        ageBand: '12-23m',
      );

      expect(capturedUri?.queryParameters['ageBand'], '12-23m');
      expect(result.books, isEmpty);
      expect(result.filteredNotice, contains('ages 0 to 5'));
    });
  });

  group('Today plan cancel and reschedule', () {
    testWidgets(
      'cancels planned activity via DELETE and restores via Undo POST',
      (tester) async {
        final methods = <String>[];
        final mockClient = MockClient((request) async {
          methods.add('${request.method} ${request.url.path}');
          if (request.method == 'DELETE') {
            return http.Response('', 204);
          }
          if (request.method == 'POST') {
            return http.Response(
              jsonEncode({
                'id': 'p-restored',
                'childId': 'c1',
                'activityId': 'a1',
                'scheduledDate': '2026-12-09',
                'status': 'planned',
                'createdAt': '2026-12-09T08:00:00.000Z',
                'updatedAt': '2026-12-09T08:00:00.000Z',
              }),
              201,
            );
          }
          return http.Response(jsonEncode([]), 200);
        });
        final apiClient = ApiClient(
          baseUrl: 'http://test',
          httpClient: mockClient,
        );
        final plan = PlanItem(
          id: 'p1',
          childId: 'c1',
          activityId: 'a1',
          scheduledDate: '2026-12-09',
          status: PlanItem.statusPlanned,
          createdAt: DateTime.utc(2026, 12, 9),
          updatedAt: DateTime.utc(2026, 12, 9),
        );
        const activity = Activity(
          id: 'a1',
          title: 'Stacking Cups',
          type: 'activity',
          language: 'en',
          domain: 'motor',
          ageBand: '12-23m',
          durationMinutes: 10,
          durationEstimate: '10 mins',
          setting: 'indoor',
          materials: ['cups'],
          instructions: ['Stack cups together.'],
          limitations: 'Supervise play.',
          status: 'reviewed_approved',
          provenanceSource: 'LittleSteps',
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: TodayScreen(
                initialState: TodayViewState.ready,
                initialPlans: [plan],
                initialActivities: {'a1': activity},
                planService: PlanService(apiClient: apiClient),
                activeChild: Child(
                  id: 'c1',
                  nickname: 'Maya',
                  ageBand: '12-23m',
                  createdAt: DateTime.utc(2026, 1),
                  updatedAt: DateTime.utc(2026, 1),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byTooltip('More options for Stacking Cups'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cancel activity'));
        await tester.pumpAndSettle();

        expect(methods, contains('DELETE /api/v1/children/c1/plans/p1'));
        expect(find.text('Stacking Cups'), findsNothing);

        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();

        expect(methods, contains('POST /api/v1/children/c1/plans'));
        expect(find.text('Stacking Cups'), findsOneWidget);
      },
    );
  });

  group('Chip discoverability and local persistence', () {
    testWidgets(
      'shows all TodayQuickFilterChips without horizontal clipping at 360dp',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: SizedBox(
                width: 328,
                child: TodayQuickFilterChips(
                  under10Mins: false,
                  noMaterials: false,
                  selectedSetting: null,
                  onUnder10MinsChanged: (_) {},
                  onNoMaterialsChanged: (_) {},
                  onSettingChanged: (_) {},
                ),
              ),
            ),
          ),
        );

        expect(find.text('Under 10 mins'), findsOneWidget);
        expect(find.text('No materials needed'), findsOneWidget);
        expect(find.text('Indoor'), findsOneWidget);
        expect(find.text('Outdoor'), findsOneWidget);
      },
    );

    test(
      'persists and hydrates LocalDataCache and weather city preference',
      () async {
        final persistence = MemoryKeyValuePersistence();

        final cache1 = LocalDataCache(persistence: persistence);
        cache1.set('/api/v1/catalog/activities', [
          {'id': 'a1', 'title': 'Peekaboo'},
        ]);
        await Future<void>.delayed(Duration.zero);

        final cache2 = LocalDataCache(persistence: persistence);
        await cache2.hydrate();
        expect(cache2.has('/api/v1/catalog/activities'), isTrue);

        final session1 = AuthSessionState(
          authService: _StubAuthService(),
          preferences: persistence,
        );
        session1.setWeatherLocation(WeatherLocation.byName('Cebu City'));
        await Future<void>.delayed(Duration.zero);

        final session2 = AuthSessionState(
          authService: _StubAuthService(),
          preferences: persistence,
        );
        await session2.hydratePreferences();
        expect(session2.weatherLocation?.name, 'Cebu City');
      },
    );

    testWidgets(
      'renders selected ChoiceChip and FilterChip with white text on forest background',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: Column(
                children: [
                  ChoiceChip(
                    label: const Text('Selected Choice'),
                    selected: true,
                    onSelected: (_) {},
                  ),
                  FilterChip(
                    label: const Text('Selected Filter'),
                    selected: true,
                    onSelected: (_) {},
                  ),
                  ChoiceChip(
                    label: const Text('Unselected Choice'),
                    selected: false,
                    onSelected: (_) {},
                  ),
                ],
              ),
            ),
          ),
        );

        Color? colorOf(String text) {
          final context = tester.element(find.text(text));
          return DefaultTextStyle.of(context).style.color;
        }

        expect(colorOf('Selected Choice'), AppColors.surfaceCard);
        expect(colorOf('Selected Filter'), AppColors.surfaceCard);
        expect(colorOf('Unselected Choice'), AppColors.textPrimary);
      },
    );
  });
}
