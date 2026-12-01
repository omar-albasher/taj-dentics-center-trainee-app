import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Lightweight domain model for cached trainee profile data.
class TraineeProfile {
  final String id;
  final String? fullName;
  final String? traineeCode;

  const TraineeProfile({
    required this.id,
    this.fullName,
    this.traineeCode,
  });
}

/// Centralized session manager for the currently authenticated trainee.
/// Ensures [trainee_safe_profile] is queried at most once per user session,
/// preventing redundant network roundtrips across repositories and screens.
class TraineeSession {
  static final TraineeSession instance = TraineeSession._();

  TraineeSession._() {
    // Automatically clear cached profile when user signs out
    try {
      Supabase.instance.client.auth.onAuthStateChange.listen((data) {
        if (data.event == AuthChangeEvent.signedOut || data.session?.user == null) {
          clear();
        }
      });
    } catch (_) {
      // Ignored in unit tests where Supabase.initialize has not been called
    }
  }

  String? _cachedUserId;
  TraineeProfile? _cachedProfile;
  Future<TraineeProfile?>? _inFlightProfileRequest;

  String? get cachedTraineeId => _cachedProfile?.id;
  String? get cachedFullName => _cachedProfile?.fullName;
  String? get cachedTraineeCode => _cachedProfile?.traineeCode;
  TraineeProfile? get cachedProfile => _cachedProfile;

  /// Retrieves the current trainee's full safe profile from [trainee_safe_profile].
  /// Guarantees deduplication if called concurrently across tabs/screens.
  Future<TraineeProfile?> getProfile({bool forceRefresh = false}) async {
    final client = Supabase.instance.client;
    final user = client.auth.currentUser;
    if (user == null) {
      clear();
      return null;
    }

    // Invalidate cache if user switched
    if (_cachedUserId != user.id) {
      clear();
      _cachedUserId = user.id;
    }

    if (!forceRefresh && _cachedProfile != null) {
      return _cachedProfile;
    }

    if (_inFlightProfileRequest != null) {
      return _inFlightProfileRequest;
    }

    _inFlightProfileRequest = () async {
      try {
        final trainee = await client
            .from('trainee_safe_profile')
            .select('id, full_name, trainee_code')
            .eq('user_id', user.id)
            .maybeSingle();

        if (trainee == null) {
          _cachedProfile = null;
          return null;
        }

        final rawName = (trainee['full_name'] as String?)?.trim();
        final rawCode = (trainee['trainee_code'] as String?)?.trim();

        _cachedProfile = TraineeProfile(
          id: trainee['id'] as String,
          fullName: (rawName != null && rawName.isNotEmpty) ? rawName : null,
          traineeCode: (rawCode != null && rawCode.isNotEmpty) ? rawCode : null,
        );
        return _cachedProfile;
      } finally {
        _inFlightProfileRequest = null;
      }
    }();

    return _inFlightProfileRequest;
  }

  /// Retrieves the current trainee's ID from [trainee_safe_profile].
  /// Delegates to [getProfile] to maintain a single network request.
  Future<String?> getTraineeId({bool forceRefresh = false}) async {
    final profile = await getProfile(forceRefresh: forceRefresh);
    return profile?.id;
  }

  /// Clears in-memory cached trainee data.
  void clear() {
    _cachedUserId = null;
    _cachedProfile = null;
    _inFlightProfileRequest = null;
  }
}

/// Shared Riverpod provider for obtaining the current trainee ID.
final traineeIdProvider = FutureProvider<String?>((ref) async {
  return TraineeSession.instance.getTraineeId();
});

/// Shared Riverpod provider for obtaining the current trainee profile.
final traineeProfileProvider = FutureProvider<TraineeProfile?>((ref) async {
  return TraineeSession.instance.getProfile();
});
