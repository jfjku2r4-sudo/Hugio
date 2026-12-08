import 'package:flutter/widgets.dart';

/// هل اللغة الحالية عربية؟ (يسجّل اعتماد الودجت على اللغة فيُعاد بناؤه عند تغييرها)
bool isAr(BuildContext c) => Localizations.localeOf(c).languageCode == 'ar';

/// يرجع النص العربي أو الإنجليزي حسب لغة التطبيق.
String tr(BuildContext c, String ar, String en) => isAr(c) ? ar : en;
