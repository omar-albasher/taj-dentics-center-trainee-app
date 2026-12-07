import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:trainee_app/core/services/survey_badge_events.dart';
import 'package:trainee_app/core/services/trainee_session.dart';
import 'package:trainee_app/features/home/presentation/home_screen.dart';
import 'package:trainee_app/features/surveys/domain/survey_model.dart';
import 'package:trainee_app/features/surveys/presentation/survey_form_screen.dart';

void main() {
  final pendingSurvey = SurveyDispatch(
    dispatchId: 'disp-4b-1',
    templateId: 'tmpl-1',
    surveyTitle: 'استبيان تقييم الجلسة',
    questions: const [
      {'id': 'q1', 'text': 'ما تقييمك للجلسة؟', 'type': 'rating', 'required': true},
      {'id': 'q2', 'text': 'ملاحظات إضافية', 'type': 'text', 'required': false},
    ],
    status: 'pending',
    dispatchedAt: DateTime(2026, 12, 7),
    isAnswered: false,
  );

  group('Phase 4B SurveyFormScreen deep link & auto-return home', () {
    testWidgets(
        'loads survey by dispatchId, submits answer, and routes straight to /home',
        (tester) async {
      String? submittedId;
      Map<String, dynamic>? submittedAnswers;

      final router = GoRouter(
        initialLocation: '/survey-form?dispatch_id=disp-4b-1',
        routes: [
          GoRoute(
            path: '/home',
            builder: (_, __) => const Scaffold(body: Text('HOME_ROOT')),
          ),
          GoRoute(
            path: '/survey-form',
            builder: (_, state) => SurveyFormScreen(
              dispatchId: state.uri.queryParameters['dispatch_id'],
              loadSurvey: (id) async {
                expect(id, 'disp-4b-1');
                return pendingSurvey;
              },
              submitSurvey: ({
                required String dispatchId,
                required Map<String, dynamic> answers,
              }) async {
                submittedId = dispatchId;
                submittedAnswers = Map<String, dynamic>.from(answers);
              },
            ),
          ),
        ],
      );

      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();

      expect(find.text('استبيان تقييم الجلسة'), findsOneWidget);
      expect(find.text('ما تقييمك للجلسة؟ *'), findsOneWidget);

      // Select 5 stars
      await tester.tap(find.byIcon(Icons.star_border).last);
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'جلسة ممتازة');

      await tester.tap(find.text('إرسال الإجابة'));
      await tester.pumpAndSettle();

      expect(submittedId, 'disp-4b-1');
      expect(submittedAnswers?['q1'], 5);
      expect(submittedAnswers?['q2'], 'جلسة ممتازة');
      expect(find.text('HOME_ROOT'), findsOneWidget);
    });

    testWidgets('shows friendly notice when deep-linked survey is already answered',
        (tester) async {
      final answeredSurvey = SurveyDispatch(
        dispatchId: 'disp-4b-2',
        templateId: 'tmpl-1',
        surveyTitle: 'استبيان مكتمل',
        questions: const [],
        status: 'answered',
        dispatchedAt: DateTime(2026, 12, 6),
        isAnswered: true,
      );

      final router = GoRouter(
        initialLocation: '/survey-form?dispatch_id=disp-4b-2',
        routes: [
          GoRoute(
            path: '/home',
            builder: (_, __) => const Scaffold(body: Text('HOME_ROOT')),
          ),
          GoRoute(
            path: '/survey-form',
            builder: (_, state) => SurveyFormScreen(
              dispatchId: state.uri.queryParameters['dispatch_id'],
              loadSurvey: (_) async => answeredSurvey,
            ),
          ),
        ],
      );

      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();

      expect(find.text('تمت الإجابة على هذا الاستبيان مسبقاً ✓'), findsOneWidget);

      await tester.tap(find.text('العودة للرئيسية'));
      await tester.pumpAndSettle();

      expect(find.text('HOME_ROOT'), findsOneWidget);
    });
  });

  group('Phase 4B HomeScreen survey badge', () {
    testWidgets(
        'displays red badge with pending count and clears when badge event refreshes to 0',
        (tester) async {
      tester.view.physicalSize = const Size(430, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var pendingCount = 2;

      const profile = TraineeProfile(
        id: 't-1',
        fullName: 'متدرب تجريبي',
        traineeCode: 'T1001',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: HomeScreen(
              enableBackgroundServices: false,
              initialProfile: profile,
              profileLoader: () async => profile,
              statsLoader: () async => const {
                'avg_attendance': '90',
                'payment_status': 'مكتمل',
                'courses_count': 1,
              },
              nextSessionLoader: () async => null,
              pendingSurveysLoader: () async => pendingCount,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.byKey(const Key('surveys_pending_badge')),
        120,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('surveys_pending_badge')), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      expect(find.text('لديك 2 استبيان بانتظار إجابتك'), findsOneWidget);

      // Simulate completing all pending surveys and emitting refresh event
      pendingCount = 0;
      SurveyBadgeEvents.instance.notifyChanged();
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('surveys_pending_badge')), findsNothing);
      expect(find.text('استبيانات الجلسات'), findsOneWidget);
    });
  });
}
