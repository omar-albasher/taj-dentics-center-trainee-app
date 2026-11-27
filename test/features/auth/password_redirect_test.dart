import 'package:flutter_test/flutter_test.dart';
import 'package:trainee_app/features/auth/domain/password_gate.dart';

void main() {
  group('resolveAuthRedirect (Phase #40 guard hardening)', () {
    String? resolve({
      required String location,
      bool hasSession = true,
      String? role = 'trainee',
      bool hasSeenIntro = true,
      PasswordGateStatus passwordStatus = PasswordGateStatus.clear,
    }) {
      return resolveAuthRedirect(
        location: location,
        hasSession: hasSession,
        role: role,
        hasSeenIntro: hasSeenIntro,
        passwordStatus: passwordStatus,
      );
    }

    group('without session', () {
      test('first launch without intro goes to intro only', () {
        expect(
          resolve(
            location: passwordRouteHome,
            hasSession: false,
            hasSeenIntro: false,
          ),
          passwordRouteIntro,
        );
        expect(
          resolve(
            location: passwordRouteIntro,
            hasSession: false,
            hasSeenIntro: false,
          ),
          isNull,
        );
      });

      test('seen intro allows login and blocks other routes', () {
        expect(
          resolve(
            location: passwordRouteLogin,
            hasSession: false,
            hasSeenIntro: true,
          ),
          isNull,
        );
        expect(
          resolve(
            location: passwordRouteHome,
            hasSession: false,
            hasSeenIntro: true,
          ),
          passwordRouteLogin,
        );
        expect(
          resolve(
            location: passwordRouteCheck,
            hasSession: false,
            hasSeenIntro: true,
          ),
          passwordRouteLogin,
        );
      });
    });

    test('intro route with session resolves to home', () {
      expect(resolve(location: passwordRouteIntro), passwordRouteHome);
    });

    test('staff roles are always sent to login', () {
      for (final role in ['admin', 'reception']) {
        expect(
          resolve(location: passwordRouteHome, role: role),
          passwordRouteLogin,
        );
      }
    });

    group('cold start / deep link before state is known', () {
      for (final status in [
        PasswordGateStatus.unknown,
        PasswordGateStatus.checking,
        PasswordGateStatus.error,
      ]) {
        test('$status blocks every safe route behind password-check and attaches next param', () {
          expect(
            resolve(location: '/home', passwordStatus: status),
            passwordRouteCheck,
          );
          expect(
            resolve(location: '/payments', passwordStatus: status),
            '$passwordRouteCheck?next=%2Fpayments',
          );
          expect(
            resolve(location: '/courses', passwordStatus: status),
            '$passwordRouteCheck?next=%2Fcourses',
          );
          expect(
            resolve(location: '/surveys', passwordStatus: status),
            '$passwordRouteCheck?next=%2Fsurveys',
          );
          expect(
            resolve(location: passwordRouteCheck, passwordStatus: status),
            isNull,
          );
          expect(
            resolve(location: '$passwordRouteCheck?next=%2Fpayments', passwordStatus: status),
            isNull,
          );
        });
      }

      test('unknown state also blocks change-password route', () {
        expect(
          resolve(
            location: passwordRouteChange,
            passwordStatus: PasswordGateStatus.unknown,
          ),
          passwordRouteCheck,
        );
      });
    });

    group('must-change state', () {
      test('redirects every route except change-password', () {
        for (final location in ['/home', '/payments', '/password-check', '/login']) {
          expect(
            resolve(
              location: location,
              passwordStatus: PasswordGateStatus.mustChange,
            ),
            passwordRouteChange,
          );
        }
        expect(
          resolve(
            location: passwordRouteChange,
            passwordStatus: PasswordGateStatus.mustChange,
          ),
          isNull,
        );
      });
    });

    group('clear state', () {
      test('sends login and change-password to home', () {
        for (final location in [
          passwordRouteLogin,
          passwordRouteChange,
        ]) {
          expect(
            resolve(location: location, passwordStatus: PasswordGateStatus.clear),
            passwordRouteHome,
          );
        }
      });

      test('sends password-check without next to home', () {
        expect(
          resolve(location: passwordRouteCheck, passwordStatus: PasswordGateStatus.clear),
          passwordRouteHome,
        );
      });

      test('redirects password-check with valid next param to target route', () {
        expect(
          resolve(
            location: '$passwordRouteCheck?next=%2Fpayments',
            passwordStatus: PasswordGateStatus.clear,
          ),
          '/payments',
        );
        expect(
          resolve(
            location: '$passwordRouteCheck?next=%2Fcourses',
            passwordStatus: PasswordGateStatus.clear,
          ),
          '/courses',
        );
        expect(
          resolve(
            location: '$passwordRouteCheck?next=%2Fcourse-materials',
            passwordStatus: PasswordGateStatus.clear,
          ),
          '/course-materials',
        );
      });

      test('rejects external or unapproved next redirects and falls back to home', () {
        expect(
          resolve(
            location: '$passwordRouteCheck?next=https%3A%2F%2Fevil.com',
            passwordStatus: PasswordGateStatus.clear,
          ),
          passwordRouteHome,
        );
        expect(
          resolve(
            location: '$passwordRouteCheck?next=%2Fadmin',
            passwordStatus: PasswordGateStatus.clear,
          ),
          passwordRouteHome,
        );
      });

      test('keeps app routes untouched', () {
        for (final location in ['/home', '/payments', '/courses']) {
          expect(
            resolve(location: location, passwordStatus: PasswordGateStatus.clear),
            isNull,
          );
        }
      });
    });
  });
}
