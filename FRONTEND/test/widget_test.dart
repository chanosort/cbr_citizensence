import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:cbr_citizensense/core/constants.dart';
import 'package:cbr_citizensense/core/theme.dart';
import 'package:cbr_citizensense/models/models.dart';
import 'package:cbr_citizensense/providers/auth_provider.dart';
import 'package:cbr_citizensense/providers/dashboard_provider.dart';
import 'package:cbr_citizensense/providers/theme_provider.dart';
import 'package:cbr_citizensense/router.dart';
import 'package:cbr_citizensense/screens/dashboard_screen.dart';
import 'package:cbr_citizensense/screens/login_screen.dart';
import 'package:cbr_citizensense/screens/splash_screen.dart';
import 'package:cbr_citizensense/screens/submit_complaint_screen.dart';
import 'package:cbr_citizensense/services/api_service.dart';
import 'package:cbr_citizensense/tour/guided_tour.dart';
import 'package:cbr_citizensense/tour/tour_steps.dart';

Widget _wrapWithProviders({
  required Widget child,
  AuthProvider? auth,
  ApiService? api,
}) {
  final mockApi = api ?? MockApiService();
  final authProv = auth ?? AuthProvider(mockApi);
  final dashProv = DashboardProvider(mockApi);
  final themeProv = ThemeProvider();
  return MultiProvider(
    providers: [
      Provider<ApiService>.value(value: mockApi),
      ChangeNotifierProvider<AuthProvider>.value(value: authProv),
      ChangeNotifierProvider<DashboardProvider>.value(value: dashProv),
      ChangeNotifierProvider<ThemeProvider>.value(value: themeProv),
    ],
    child: MaterialApp(
      theme: buildTheme(),
      home: child,
    ),
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  CitizenDashboardStats sampleCitizenStats({double? rating = 4.2, int total = 10}) =>
      CitizenDashboardStats(
        totalComplaints: total,
        pending: 3,
        inProgress: 2,
        solved: 5,
        pendingDelta: 10,
        inProgressDelta: -5,
        solvedDelta: 25,
        serviceLevelPercent: 50,
        target: 75,
        feedbackAverage: rating,
        feedbackCount: rating == null ? 0 : 2,
        daily: List.generate(14, (i) => CitizenDashboardDay(
          date: DateTime(2026, 11, 18).add(Duration(days: i)),
          pending: i == 13 ? 3 : 0,
          inProgress: i == 12 ? 2 : 0,
        )),
      );

  Widget citizenAnalytics({
    CitizenDashboardStats? stats,
    bool loading = false,
    String? error,
    bool hasComplaints = true,
    VoidCallback? onRetry,
  }) => MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: CitizenAnalyticsSection(
              stats: stats,
              loading: loading,
              error: error,
              days: 14,
              hasComplaints: hasComplaints,
              onRetry: onRetry ?? () {},
              onRangeChanged: (_) {},
            ),
          ),
        ),
      );

  testWidgets('citizen analytics shows loading placeholders', (tester) async {
    await tester.pumpWidget(citizenAnalytics(loading: true));
    expect(find.byKey(const Key('citizen-analytics-skeleton')), findsOneWidget);
  });

  testWidgets('citizen analytics fits a narrow layout', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(citizenAnalytics(stats: sampleCitizenStats()));
    expect(find.text('Total Complaints'), findsNWidgets(2));
    expect(find.text('Service Level'), findsNothing);
    expect(find.textContaining('Target'), findsNothing);
    expect(find.text('10'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('citizen trend legend wraps on a narrow card', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: const Scaffold(
        body: Center(
          child: SizedBox(width: 146, child: CitizenTrendLegend()),
        ),
      ),
    ));
    expect(tester.takeException(), isNull);
  });

  testWidgets('citizen analytics fits a wide layout', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(citizenAnalytics(stats: sampleCitizenStats()));
    expect(find.text('Pending'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('citizen analytics shows the no complaints state', (tester) async {
    await tester.pumpWidget(citizenAnalytics(
      stats: sampleCitizenStats(total: 0),
      hasComplaints: false,
    ));
    expect(find.text('You have no complaints yet. Tap Submit a complaint to start.'), findsOneWidget);
  });

  testWidgets('citizen analytics handles no ratings', (tester) async {
    await tester.pumpWidget(citizenAnalytics(stats: sampleCitizenStats(rating: null)));
    expect(find.text('No ratings yet'), findsOneWidget);
    expect(find.text('Rate your resolved complaints to see your average here.'), findsOneWidget);
    expect(find.text('NaN'), findsNothing);
  });

  testWidgets('citizen analytics error state retries', (tester) async {
    var retried = false;
    await tester.pumpWidget(citizenAnalytics(
      error: 'Analytics unavailable',
      onRetry: () => retried = true,
    ));
    expect(find.text('Analytics unavailable'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    expect(retried, isTrue);
  });

  group('Complaint validation on mobile', () {
    Future<void> openComplaintForm(WidgetTester tester, {ApiService? api}) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      api ??= MockApiService();
      final auth = AuthProvider(api);
      await tester.runAsync(() => auth.login('citizen@gmail.com', 'password123'));
      await tester.pumpWidget(_wrapWithProviders(
        child: const SubmitComplaintScreen(),
        api: api,
        auth: auth,
      ));
      await tester.pumpAndSettle();
    }

    final description = find.widgetWithText(TextFormField, 'What happened? *');
    final submit = find.widgetWithText(ElevatedButton, 'Submit complaint');

    testWidgets('scrolls the description and required-field error into view',
        (tester) async {
      await openComplaintForm(tester);
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.pumpAndSettle();

      final reason = find.descendant(
        of: description,
        matching:
            find.text('Describe what happened and who or what was affected.'),
      );
      expect(reason.hitTestable(), findsOneWidget);
      expect(description.hitTestable(), findsOneWidget);
      expect(find.text('Purok is required.'), findsOneWidget);
      expect(find.text('Landmark is required.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('explains rejection under the description and clears it on edit',
        (tester) async {
      await openComplaintForm(tester);
      await tester.enterText(description, 'Drain');
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: description,
          matching: find.textContaining('Use at least 20 characters.'),
        ).hitTestable(),
        findsOneWidget,
      );

      const text = 'aaaaaaaaaaaaaaaaaaaaaa';
      await tester.enterText(description, text);
      await tester.pumpAndSettle();

      final reason = find.descendant(
        of: description,
        matching: find.text(
            'Remove the repeated characters and explain what happened in words.'),
      );
      expect(reason.hitTestable(), findsOneWidget);
      expect(tester.widget<TextFormField>(description).controller!.text, text);

      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(reason.hitTestable(), findsOneWidget);

      await tester.enterText(description, 'The drain is blocked and overflowing.');
      await tester.pump();
      expect(reason, findsNothing);
      await tester.pump(const Duration(milliseconds: 550));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('shows feedback beneath the description with the keyboard open',
        (tester) async {
      final api = _DelayedClassificationApi();
      await openComplaintForm(tester, api: api);
      tester.view.viewInsets = const FakeViewPadding(bottom: 340);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();

      const invalid = 'superlongtextwithoutdetails';
      await tester.enterText(description, invalid);
      await tester.pumpAndSettle();

      final reason = find.descendant(
        of: description,
        matching: find.textContaining('Use at least four meaningful words.'),
      );
      final input = find.descendant(
        of: description,
        matching: find.byType(EditableText),
      );
      expect(reason.hitTestable(), findsOneWidget);
      expect(tester.getRect(reason).bottom, lessThan(300));
      expect(tester.getRect(reason).top, greaterThan(tester.getRect(input).bottom));
      expect(tester.widget<EditableText>(input).focusNode.hasFocus, isTrue);
      expect(tester.widget<EditableText>(input).controller.text, invalid);

      await tester.enterText(description, 'Something happened last Tuesday.');
      await tester.pumpAndSettle();
      expect(reason, findsNothing);
      expect(find.text('Checking description…'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 300));

      const rejected = 'Name the city service affected and explain what needs to be fixed.';
      api.result.complete(const Classification(
        category: '',
        sentiment: 'neutral',
        priority: Priority.low,
        confidence: 0,
        triageStatus: 'REJECTED',
        userFeedbackMessage: rejected,
      ));
      await tester.pumpAndSettle();
      final serverReason = find.descendant(
        of: description,
        matching: find.text(rejected),
      );
      expect(serverReason.hitTestable(), findsOneWidget);
      expect(tester.getRect(serverReason).bottom, lessThan(300));
      expect(tester.widget<EditableText>(input).focusNode.hasFocus, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('reveals a late server rejection after submit on mobile',
        (tester) async {
      final api = _DelayedClassificationApi();
      await openComplaintForm(tester, api: api);
      const text = 'Something happened last Tuesday.';
      await tester.enterText(description, text);
      await tester.pump(const Duration(milliseconds: 550));

      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(find.text('Landmark is required.'), findsOneWidget);

      const reason = 'Describe which city service was affected and what help is needed.';
      api.result.complete(const Classification(
        category: '',
        sentiment: 'neutral',
        priority: Priority.low,
        confidence: 0,
        triageStatus: 'REJECTED',
        userFeedbackMessage: reason,
      ));
      await tester.pumpAndSettle();

      expect(
        find.descendant(of: description, matching: find.text(reason))
            .hitTestable(),
        findsOneWidget,
      );
      expect(description.hitTestable(), findsOneWidget);
      expect(tester.widget<TextFormField>(description).controller!.text, text);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('Login page hides How it Works and shows login fields', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(_wrapWithProviders(child: const LoginScreen()));
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('How it Works'), findsNothing);
    expect(find.text('Username or email address'), findsOneWidget);
    expect(find.text('Password'), findsOneWidget);
    expect(find.text('Log in'), findsOneWidget);
  });

  testWidgets('No announcement prompt appears when there are no announcements', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final api = MockApiService();
    final auth = AuthProvider(api);
    await tester.runAsync(() => auth.login('citizen@gmail.com', 'password123'));
    final user = auth.user!;

    // Pre-mark tour as seen so we isolate checking that no announcement dialog opens.
    SharedPreferences.setMockInitialValues({
      GuidedTourController.dashboardFlagKey(user.id, UserRole.citizen): true,
    });

    await tester.pumpWidget(_wrapWithProviders(
      auth: auth,
      api: api,
      child: const DashboardScreen(),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();

    expect(find.text('City Announcements'), findsNothing);
    expect(find.textContaining('Hello,'), findsOneWidget);
  });

  testWidgets('Landing announcements fit a narrow screen and can be paged',
      (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final api = _AnnouncementsApi();
    final auth = AuthProvider(api);
    await tester.runAsync(() => auth.login('citizen@gmail.com', 'password123'));
    SharedPreferences.setMockInitialValues({
      GuidedTourController.dashboardFlagKey(auth.user!.id, UserRole.citizen):
          true,
    });

    await tester.pumpWidget(_wrapWithProviders(
      auth: auth,
      api: api,
      child: const DashboardScreen(),
    ));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.campaign_outlined).hitTestable(), findsOneWidget);
    expect(find.text('City Announcements').hitTestable(), findsOneWidget);
    expect(find.text('ADVISORY').hitTestable(), findsOneWidget);
    expect(find.text('Road maintenance'), findsOneWidget);
    expect(find.text('1 of 2'), findsOneWidget);

    final dialogBody = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(SingleChildScrollView),
    );
    await tester.drag(dialogBody, const Offset(0, -250));
    await tester.pumpAndSettle();
    expect(find.text('City Announcements').hitTestable(), findsOneWidget);

    await tester.tap(find.byTooltip('Next announcement'));
    await tester.pumpAndSettle();
    expect(find.text('Community cleanup').hitTestable(), findsOneWidget);
    expect(find.text('2 of 2'), findsOneWidget);

    await tester.tap(find.byTooltip('Previous announcement'));
    await tester.pumpAndSettle();
    expect(find.text('Road maintenance').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('City Announcements'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Splash screen shows logo and title, then navigates to Login', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final api = MockApiService();
    final auth = AuthProvider(api);
    final router = buildRouter(auth, showSplash: true);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<ApiService>.value(value: api),
          ChangeNotifierProvider<AuthProvider>.value(value: auth),
          ChangeNotifierProvider<DashboardProvider>.value(value: DashboardProvider(api)),
          ChangeNotifierProvider<ThemeProvider>.value(value: ThemeProvider()),
        ],
        child: MaterialApp.router(
          theme: buildTheme(),
          routerConfig: router,
        ),
      ),
    );

    // Let redirect to /splash settle for 1 frame.
    await tester.pump();
    expect(find.byType(SplashScreen), findsOneWidget);
    expect(find.text('Cabadbaran CitizenSense'), findsOneWidget);
    expect(find.text('City Government of Cabadbaran'), findsOneWidget);

    // Advance past the 5-second splash animation and route fade.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    expect(find.byType(LoginScreen), findsOneWidget);
  });

  testWidgets('Skipping the first-login tour opens announcements once', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    SharedPreferences.setMockInitialValues({
      GuidedTourController.newAccountFlagKey(1, UserRole.citizen): true,
    });
    final api = _AnnouncementsApi();
    final auth = AuthProvider(api);
    await tester.runAsync(() => auth.login('citizen@gmail.com', 'password123'));
    final user = auth.user!;

    await tester.pumpWidget(_wrapWithProviders(
      auth: auth,
      api: api,
      child: const DashboardScreen(),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pump(const Duration(milliseconds: 800));

    // The tour opens before the announcement dialog.
    expect(find.text('City Announcements'), findsNothing);
    expect(find.text(TourCopy.okayButton), findsOneWidget);
    expect(find.text(TourCopy.skipButton), findsOneWidget);
    expect(find.textContaining('1 of '), findsOneWidget);

    // Tap "Okay" -> advances to step 2.
    await tester.tap(find.text(TourCopy.okayButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pump(const Duration(milliseconds: 800));
    expect(find.textContaining('2 of '), findsOneWidget);

    // Tap "Skip" -> closes the tour and saves the flag.
    await tester.tap(find.text(TourCopy.skipButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    expect(find.text(TourCopy.okayButton), findsNothing);
    expect(find.text(TourCopy.skipButton), findsNothing);

    final seen = await GuidedTourController.hasSeen(
      GuidedTourController.dashboardFlagKey(user.id, UserRole.citizen),
    );
    expect(seen, isTrue);

    expect(find.text('City Announcements').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    // Dashboard remounts do not replay the first-login welcome sequence.
    await tester.pumpWidget(_wrapWithProviders(
      auth: auth,
      api: api,
      child: DashboardScreen(key: UniqueKey()),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text(TourCopy.okayButton), findsNothing);
    expect(find.text(TourCopy.skipButton), findsNothing);
  });

  testWidgets('Finishing the tour opens the styled City Announcements dialog',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues({
      GuidedTourController.newAccountFlagKey(1, UserRole.citizen): true,
    });
    final api = _AnnouncementsApi();
    final auth = AuthProvider(api);
    await tester.runAsync(() => auth.login('citizen@gmail.com', 'password123'));
    await tester.pumpWidget(_wrapWithProviders(
      auth: auth,
      api: api,
      child: const DashboardScreen(),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pump(const Duration(milliseconds: 800));

    final next = find.text(TourCopy.okayButton);
    expect(next, findsOneWidget);
    final done = find.text(TourCopy.lastButton);
    for (var step = 0;
        step < TourCopy.citizenDashboardSteps.length && next.evaluate().isNotEmpty;
        step++) {
      expect(find.text('City Announcements'), findsNothing);
      await tester.tap(next);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 800));
      await tester.pump(const Duration(milliseconds: 800));
    }
    expect(done, findsOneWidget);
    expect(find.text('City Announcements'), findsNothing);
    await tester.tap(done);
    await tester.pumpAndSettle();

    expect(find.text(TourCopy.skipButton), findsNothing);
    expect(find.text('City Announcements').hitTestable(), findsOneWidget);
    expect(find.byIcon(Icons.campaign_outlined).hitTestable(), findsOneWidget);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('City Announcements'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('interrupted tour stays hidden on relogin but help can replay it', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    SharedPreferences.setMockInitialValues({
      GuidedTourController.newAccountFlagKey(1, UserRole.citizen): true,
    });
    final api = MockApiService();
    final auth = AuthProvider(api);
    await tester.runAsync(() => auth.login('citizen@gmail.com', 'password123'));
    final flagKey = GuidedTourController.dashboardFlagKey(auth.user!.id, UserRole.citizen);

    await tester.pumpWidget(_wrapWithProviders(
      auth: auth,
      api: api,
      child: const DashboardScreen(),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pump(const Duration(milliseconds: 800));

    expect(find.text(TourCopy.okayButton), findsOneWidget);
    expect(await GuidedTourController.hasSeen(flagKey), isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
    auth.logout();
    await tester.runAsync(() => auth.login('citizen@gmail.com', 'password123'));
    await tester.pumpWidget(_wrapWithProviders(
      auth: auth,
      api: api,
      child: DashboardScreen(key: UniqueKey()),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pump(const Duration(milliseconds: 800));

    expect(find.text(TourCopy.okayButton), findsNothing);
    await tester.tap(find.byTooltip('Replay guided tour'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pump(const Duration(milliseconds: 800));
    expect(find.text(TourCopy.okayButton), findsOneWidget);
  });

  testWidgets('existing citizen does not get the automatic tour', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    SharedPreferences.setMockInitialValues({});
    final api = MockApiService();
    final auth = AuthProvider(api);
    await tester.runAsync(() => auth.login('citizen@gmail.com', 'password123'));

    await tester.pumpWidget(_wrapWithProviders(
      auth: auth,
      api: api,
      child: const DashboardScreen(),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pump(const Duration(milliseconds: 800));

    expect(find.text(TourCopy.okayButton), findsNothing);
    expect(find.byTooltip('Replay guided tour'), findsOneWidget);
  });

  for (final size in const [
    Size(1280, 800),
    Size(390, 844),
    Size(360, 640),
    Size(800, 400),
  ]) {
    testWidgets('Tour bubble fits within SafeArea at ${size.width.toInt()}x${size.height.toInt()}', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      SharedPreferences.setMockInitialValues({
        GuidedTourController.newAccountFlagKey(1, UserRole.citizen): true,
      });
      final api = MockApiService();
      final auth = AuthProvider(api);
      await tester.runAsync(() => auth.login('citizen@gmail.com', 'password123'));

      await tester.pumpWidget(_wrapWithProviders(
        auth: auth,
        api: api,
        child: const DashboardScreen(),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 800));
      await tester.pump(const Duration(milliseconds: 800));

      for (var step = 0; step < 5; step++) {
        final bubbleFinder = find.byKey(const ValueKey('tour_bubble_card'));
        if (bubbleFinder.evaluate().isEmpty) break;

        final rect = tester.getRect(bubbleFinder);
        expect(rect.width, lessThanOrEqualTo(360.0 + 0.1));
        expect(rect.left, greaterThanOrEqualTo(15.5));
        expect(rect.right, lessThanOrEqualTo(size.width - 15.5));
        expect(rect.top, greaterThanOrEqualTo(0.0));
        expect(rect.bottom, lessThanOrEqualTo(size.height));

        if (size.width == 390 && find.text('Status & Updates').evaluate().isNotEmpty) {
          final headerRect = tester.getRect(find.text('Recent Complaints'));
          expect(rect.top, greaterThanOrEqualTo(headerRect.bottom));
        }

        final gotIt = find.text(TourCopy.lastButton);
        if (gotIt.evaluate().isNotEmpty) {
          await tester.tap(gotIt);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 800));
          break;
        }
        await tester.tap(find.text(TourCopy.okayButton));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 800));
        await tester.pump(const Duration(milliseconds: 800));
      }
    });
  }

  testWidgets('Guided tour does not show for admin or staff', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    SharedPreferences.setMockInitialValues({});
    final api = MockApiService();
    final auth = AuthProvider(api);
    await tester.runAsync(() => auth.login('admin@admin.com', 'password123'));

    await tester.pumpWidget(_wrapWithProviders(
      auth: auth,
      api: api,
      child: const DashboardScreen(),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));

    expect(find.text(TourCopy.okayButton), findsNothing);
    expect(find.byTooltip('Replay guided tour'), findsNothing);
  });
}

class _DelayedClassificationApi extends MockApiService {
  final result = Completer<Classification>();

  @override
  Future<Classification> classify({
    int? categoryId,
    int? locationId,
    required String description,
  }) => result.future;
}

class _AnnouncementsApi extends MockApiService {
  @override
  Future<List<AnnouncementItem>> publicAnnouncements() async => [
        AnnouncementItem.fromJson({
          'id': 1,
          'title': 'Road maintenance',
          'content': List.filled(
                  15, 'Use the posted detour while the city repairs the road.')
              .join('\n\n'),
          'category': 'Advisory',
        }),
        AnnouncementItem.fromJson({
          'id': 2,
          'title': 'Community cleanup',
          'content': 'Meet at the public market on Saturday morning.',
          'category': 'Event',
        }),
      ];
}
