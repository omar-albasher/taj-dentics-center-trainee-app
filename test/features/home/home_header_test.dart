import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trainee_app/core/constants/app_colors.dart';
import 'package:trainee_app/core/services/trainee_session.dart';
import 'package:trainee_app/features/home/presentation/home_screen.dart';

Widget _buildRealHomeApp({
  TraineeProfile profile = const TraineeProfile(
    id: 't-12345',
    fullName: 'صالح جميل نمر',
    traineeCode: 'T10031',
  ),
  double textScale = 1.0,
}) {
  return MaterialApp(
    home: Builder(
      builder: (context) {
        final mq = MediaQuery.of(context);
        return MediaQuery(
          data: mq.copyWith(textScaler: TextScaler.linear(textScale)),
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: HomeScreen(
              enableBackgroundServices: false,
              initialProfile: profile,
              profileLoader: () async => profile,
              statsLoader: () async => const {
                'avg_attendance': '100',
                'payment_status': 'مكتمل',
                'courses_count': 1,
              },
              nextSessionLoader: () async => null,
            ),
          ),
        );
      },
    ),
  );
}

void main() {
  group('TraineeProfile and Session Cache Tests', () {
    test('TraineeProfile stores and exposes id, fullName, and traineeCode correctly', () {
      const profile = TraineeProfile(
        id: 't-12345',
        fullName: 'صالح جميل نمر',
        traineeCode: 'T10031',
      );

      expect(profile.id, 't-12345');
      expect(profile.fullName, 'صالح جميل نمر');
      expect(profile.traineeCode, 'T10031');
    });

    test('TraineeProfile handles null fullName and traineeCode safely', () {
      const profile = TraineeProfile(
        id: 't-99999',
        fullName: null,
        traineeCode: null,
      );

      expect(profile.id, 't-99999');
      expect(profile.fullName, isNull);
      expect(profile.traineeCode, isNull);
    });

    test('TraineeSession clear removes cached profile state', () {
      final session = TraineeSession.instance;
      session.clear();

      expect(session.cachedProfile, isNull);
      expect(session.cachedTraineeId, isNull);
      expect(session.cachedFullName, isNull);
      expect(session.cachedTraineeCode, isNull);
    });
  });

  group('Real HomeScreen Layout, Pinning & Overflow Tests', () {
    testWidgets(
      'Portrait mode pins header/stats/title while scrolling services list',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        await tester.pumpWidget(_buildRealHomeApp());
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byType(Image), findsOneWidget);
        expect(find.text('صالح جميل نمر'), findsOneWidget);
        expect(find.text('#T10031'), findsOneWidget);
        expect(find.text('الخدمات'), findsOneWidget);
        expect(find.text('مسح الـ QR Code لتسجيل حضورك'), findsOneWidget);
        expect(find.text('الاستبيانات'), findsOneWidget);

        final codeWidget = tester.widget<Text>(find.text('#T10031'));
        expect(codeWidget.style?.color, AppColors.gold);

        // Logout item must be positioned below Surveys inside the services list
        await tester.scrollUntilVisible(
          find.text('تسجيل الخروج من الحساب'),
          120,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        final servicesTitleYBefore = tester.getTopLeft(find.text('الخدمات')).dy;
        final surveysYBefore = tester.getTopLeft(find.text('الاستبيانات')).dy;
        final logoutYBefore = tester
            .getTopLeft(find.text('تسجيل الخروج من الحساب'))
            .dy;
        expect(logoutYBefore, greaterThan(surveysYBefore));

        // Drag the services list upward and verify the top section remains pinned
        await tester.drag(find.byType(ListView), const Offset(0, -150));
        await tester.pumpAndSettle();

        final servicesTitleYAfter = tester.getTopLeft(find.text('الخدمات')).dy;
        expect(servicesTitleYAfter, equals(servicesTitleYBefore));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Long trainee name truncates with ellipsis without horizontal overflow',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        const longName =
            'عبد الرحمن محمد زين العابدين باسم اللحام السعدي الحسني';
        await tester.pumpWidget(
          _buildRealHomeApp(
            profile: const TraineeProfile(
              id: 't-long',
              fullName: longName,
              traineeCode: 'T10031',
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        final nameWidget = tester.widget<Text>(find.text(longName));
        expect(nameWidget.maxLines, 1);
        expect(nameWidget.overflow, TextOverflow.ellipsis);
      },
    );

    testWidgets(
      'Landscape compact height (800x360) falls back to full scrollable ListView without overflow',
      (tester) async {
        tester.view.physicalSize = const Size(800, 360);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        await tester.pumpWidget(_buildRealHomeApp());
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('صالح جميل نمر'), findsOneWidget);

        // In compact landscape mode, scrolling down moves the entire page (including "الخدمات")
        await tester.scrollUntilVisible(
          find.text('الخدمات'),
          100,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        final servicesYBefore = tester.getTopLeft(find.text('الخدمات')).dy;

        await tester.drag(find.byType(ListView), const Offset(0, -120));
        await tester.pumpAndSettle();
        final servicesYAfter = tester.getTopLeft(find.text('الخدمات')).dy;

        expect(servicesYAfter, lessThan(servicesYBefore));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Large accessibility font scale (2.0x on 360x640 and 2.5x on 390x844) renders without overflow',
      (tester) async {
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        await tester.pumpWidget(_buildRealHomeApp(textScale: 2.0));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        tester.view.physicalSize = const Size(390, 844);
        await tester.pumpWidget(_buildRealHomeApp(textScale: 2.5));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  });
}
