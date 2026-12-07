import 'package:flutter/foundation.dart';

/// إشعار خفيف لتحديث شارة الاستبيانات في الشاشة الرئيسية عند الإجابة أو وصول تنبيه جديد.
class SurveyBadgeEvents extends ChangeNotifier {
  SurveyBadgeEvents._();
  static final SurveyBadgeEvents instance = SurveyBadgeEvents._();

  void notifyChanged() {
    notifyListeners();
  }
}
