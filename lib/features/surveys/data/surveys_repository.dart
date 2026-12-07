import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/services/survey_badge_events.dart';
import '../../../core/services/trainee_session.dart';
import '../domain/survey_model.dart';

class SurveysRepository {
  final SupabaseClient? _injectedClient;

  SurveysRepository({SupabaseClient? client}) : _injectedClient = client;

  SupabaseClient get _client => _injectedClient ?? Supabase.instance.client;

  Future<List<dynamic>> _getEnrollmentIds({String? explicitTraineeId}) async {
    final traineeId =
        explicitTraineeId ?? await TraineeSession.instance.getTraineeId();
    if (traineeId == null) return const [];

    final enrollments = await _client
        .from('enrollments')
        .select('id')
        .eq('trainee_id', traineeId);

    if ((enrollments as List).isEmpty) return const [];
    return enrollments.map((e) => e['id']).take(50).toList();
  }

  Future<List<SurveyDispatch>> getMySurveys({String? explicitTraineeId}) async {
    final ids = await _getEnrollmentIds(explicitTraineeId: explicitTraineeId);
    if (ids.isEmpty) return [];

    final response = await _client
        .from('survey_dispatches')
        .select('*, survey_templates(title, questions)')
        .inFilter('enrollment_id', ids)
        .order('dispatched_at', ascending: false)
        .limit(50);

    return (response as List)
        .map((e) => SurveyDispatch.fromMap(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<int> getPendingSurveysCount({String? explicitTraineeId}) async {
    try {
      final ids = await _getEnrollmentIds(explicitTraineeId: explicitTraineeId);
      if (ids.isEmpty) return 0;

      final response = await _client
          .from('survey_dispatches')
          .select('id')
          .inFilter('enrollment_id', ids)
          .neq('status', 'answered')
          .limit(50);

      return (response as List).length;
    } catch (_) {
      return 0;
    }
  }

  Future<SurveyDispatch?> getSurveyByDispatchId(String dispatchId) async {
    final response = await _client
        .from('survey_dispatches')
        .select('*, survey_templates(title, questions)')
        .eq('id', dispatchId)
        .maybeSingle();

    if (response == null) return null;
    return SurveyDispatch.fromMap(Map<String, dynamic>.from(response));
  }

  Future<void> submitAnswer({
    required String dispatchId,
    required Map<String, dynamic> answers,
  }) async {
    await _client.rpc('submit_survey_response', params: {
      'p_dispatch_id': dispatchId,
      'p_answers': answers,
    });
    SurveyBadgeEvents.instance.notifyChanged();
  }
}
