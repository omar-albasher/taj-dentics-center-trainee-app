import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/router/app_router.dart';
import '../../../core/services/survey_badge_events.dart';
import '../../../core/utils/app_error_handler.dart';
import '../../../core/utils/responsive.dart';
import '../data/surveys_repository.dart';
import '../domain/survey_model.dart';

class SurveyFormScreen extends StatefulWidget {
  final SurveyDispatch? survey;
  final String? dispatchId;
  final Future<SurveyDispatch?> Function(String dispatchId)? loadSurvey;
  final Future<void> Function({
    required String dispatchId,
    required Map<String, dynamic> answers,
  })? submitSurvey;
  final VoidCallback? onSubmitted;

  const SurveyFormScreen({
    super.key,
    this.survey,
    this.dispatchId,
    this.loadSurvey,
    this.submitSurvey,
    this.onSubmitted,
  }) : assert(survey != null || dispatchId != null);

  @override
  State<SurveyFormScreen> createState() => _SurveyFormScreenState();
}

class _SurveyFormScreenState extends State<SurveyFormScreen> {
  final _repo = SurveysRepository();
  final Map<String, dynamic> _answers = {};

  SurveyDispatch? _survey;
  bool _loadingSurvey = false;
  String? _loadError;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _survey = widget.survey;
    if (_survey == null) {
      _fetchSurvey();
    }
  }

  Future<void> _fetchSurvey() async {
    final id = widget.dispatchId;
    if (id == null || id.isEmpty) {
      setState(() => _loadError = 'معرّف الاستبيان غير صالح');
      return;
    }

    setState(() {
      _loadingSurvey = true;
      _loadError = null;
    });

    try {
      final fetched = widget.loadSurvey != null
          ? await widget.loadSurvey!(id)
          : await _repo.getSurveyByDispatchId(id);
      if (!mounted) return;
      if (fetched == null) {
        setState(() {
          _loadingSurvey = false;
          _loadError = 'هذا الاستبيان غير موجود أو انتهت صلاحيته';
        });
        return;
      }
      setState(() {
        _survey = fetched;
        _loadingSurvey = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingSurvey = false;
        _loadError = AppErrorHandler.friendlyMessage(e);
      });
    }
  }

  void _navigateHome() {
    if (widget.onSubmitted != null) {
      widget.onSubmitted!();
    } else {
      context.go(AppRouter.home);
    }
  }

  Future<void> _submit() async {
    final survey = _survey;
    if (survey == null) return;

    for (final q in survey.questions) {
      if (q is! Map) continue;
      final qId = q['id']?.toString();
      final type = q['type']?.toString() ?? '';
      // سؤال بنوع غير مدعوم لا يمكن الإجابة عليه — لا نحظر الإرسال بسببه
      if (type != 'rating' && type != 'text') continue;
      final answer = qId == null ? null : _answers[qId];
      final answered =
          answer != null && (answer is! String || answer.trim().isNotEmpty);
      if (q['required'] == true && !answered) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('يرجى الإجابة على جميع الأسئلة الإلزامية'),
            backgroundColor: AppColors.error,
          ),
        );
        return;
      }
    }

    setState(() => _submitting = true);

    try {
      if (widget.submitSurvey != null) {
        await widget.submitSurvey!(
          dispatchId: survey.dispatchId,
          answers: _answers,
        );
        SurveyBadgeEvents.instance.notifyChanged();
      } else {
        await _repo.submitAnswer(
          dispatchId: survey.dispatchId,
          answers: _answers,
        );
      }

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('شكراً! تم إرسال إجابتك بنجاح ✓'),
          backgroundColor: AppColors.success,
        ),
      );

      _navigateHome();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppErrorHandler.friendlyMessage(e)),
          backgroundColor: AppColors.error,
        ),
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final survey = _survey;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          survey?.surveyTitle ?? 'الاستبيان',
          style: TextStyle(
            fontFamily: 'Cairo',
            fontSize: Responsive.fontSize(context, 16),
            color: AppColors.gold,
          ),
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios, color: AppColors.gold),
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go(AppRouter.home);
            }
          },
        ),
      ),
      body: _buildBody(context, survey),
    );
  }

  Widget _buildBody(BuildContext context, SurveyDispatch? survey) {
    if (_loadingSurvey) {
      return const Center(
        child: CircularProgressIndicator(color: AppColors.gold),
      );
    }

    if (_loadError != null || survey == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, size: 60, color: AppColors.error),
              const SizedBox(height: 16),
              Text(
                _loadError ?? 'تعذر تحميل بيانات الاستبيان',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontFamily: 'Cairo',
                  fontSize: 15,
                ),
              ),
              const SizedBox(height: 20),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                alignment: WrapAlignment.center,
                children: [
                  if (widget.dispatchId != null)
                    OutlinedButton.icon(
                      onPressed: _fetchSurvey,
                      icon: const Icon(Icons.refresh, color: AppColors.gold),
                      label: const Text(
                        'إعادة المحاولة',
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          color: AppColors.gold,
                        ),
                      ),
                    ),
                  ElevatedButton(
                    onPressed: _navigateHome,
                    child: const Text(
                      'العودة للرئيسية',
                      style: TextStyle(fontFamily: 'Cairo'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    if (survey.isAnswered) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.check_circle_outline,
                  size: 64, color: AppColors.success),
              const SizedBox(height: 16),
              const Text(
                'تمت الإجابة على هذا الاستبيان مسبقاً ✓',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontFamily: 'Cairo',
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 20),
              ElevatedButton(
                onPressed: _navigateHome,
                child: const Text(
                  'العودة للرئيسية',
                  style: TextStyle(fontFamily: 'Cairo'),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return ListView(
      padding: Responsive.pagePadding(context).copyWith(
        top: Responsive.spacing(context, 24),
        bottom: Responsive.spacing(context, 24),
      ),
      children: [
        ...survey.questions.asMap().entries.map((entry) {
          final index = entry.key;
          final q = entry.value;
          if (q is! Map) return const SizedBox.shrink();
          return Padding(
            padding: EdgeInsets.only(bottom: Responsive.spacing(context, 24)),
            child: _buildQuestion(context, q, index),
          );
        }),
        SizedBox(height: Responsive.spacing(context, 16)),
        SizedBox(
          height: Responsive.buttonHeight(context),
          child: ElevatedButton(
            onPressed: _submitting ? null : _submit,
            child: _submitting
                ? const SizedBox(
                    height: 24,
                    width: 24,
                    child: CircularProgressIndicator(
                      color: Colors.black,
                      strokeWidth: 2,
                    ),
                  )
                : Text(
                    'إرسال الإجابة',
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: Responsive.fontSize(context, 16),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
          ),
        ),
      ],
    );
  }

  Widget _buildQuestion(BuildContext context, Map q, int index) {
    final qId = q['id']?.toString() ?? 'q_$index';
    final text = q['text']?.toString() ?? '';
    final type = q['type']?.toString() ?? '';
    final required = q['required'] == true;

    return Container(
      padding: EdgeInsets.all(Responsive.spacing(context, 20)),
      decoration: BoxDecoration(
        color: AppColors.cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: EdgeInsets.all(Responsive.spacing(context, 6)),
                decoration: BoxDecoration(
                  color: AppColors.gold.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '${index + 1}',
                  style: TextStyle(
                    fontSize: Responsive.fontSize(context, 14),
                    fontWeight: FontWeight.w700,
                    color: AppColors.gold,
                    fontFamily: 'Cairo',
                  ),
                ),
              ),
              SizedBox(width: Responsive.spacing(context, 10)),
              Expanded(
                child: Text(
                  '$text${required ? ' *' : ''}',
                  style: TextStyle(
                    fontSize: Responsive.fontSize(context, 15),
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                    fontFamily: 'Cairo',
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: Responsive.spacing(context, 16)),
          if (type == 'rating') _buildRating(context, qId),
          if (type == 'text') _buildTextField(context, qId),
          if (type != 'rating' && type != 'text')
            Text(
              'نوع سؤال غير مدعوم في هذا الإصدار',
              style: TextStyle(
                fontSize: Responsive.fontSize(context, 13),
                color: AppColors.textSecondary,
                fontFamily: 'Cairo',
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildRating(BuildContext context, String qId) {
    final current = (_answers[qId] as int?) ?? 0;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(5, (i) {
        final val = i + 1;
        return GestureDetector(
          onTap: () => setState(() => _answers[qId] = val),
          child: Padding(
            padding: EdgeInsets.symmetric(
                horizontal: Responsive.spacing(context, 4)),
            child: Icon(
              val <= current ? Icons.star : Icons.star_border,
              color: AppColors.gold,
              size: Responsive.iconSize(context, 36),
            ),
          ),
        );
      }),
    );
  }

  Widget _buildTextField(BuildContext context, String qId) {
    return TextField(
      maxLines: 3,
      style: TextStyle(
        color: AppColors.textPrimary,
        fontFamily: 'Cairo',
        fontSize: Responsive.fontSize(context, 14),
      ),
      decoration: InputDecoration(
        hintText: 'اكتب ملاحظاتك هنا...',
        hintStyle: TextStyle(
          color: AppColors.textSecondary,
          fontFamily: 'Cairo',
          fontSize: Responsive.fontSize(context, 13),
        ),
      ),
      onChanged: (val) => _answers[qId] = val,
    );
  }
}
