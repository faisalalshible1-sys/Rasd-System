// فحص كلمات المرور المسرَّبة (الإصدار 3.6.2) بديلاً مجانياً عن ميزة Supabase المدفوعة.
//
// تُرسَل أول خمسة أحرف من بصمة SHA-1 للكلمة فقط إلى خدمة Have I Been Pwned (طريقة k-anonymity)،
// ويُقارَن الباقي محلياً؛ فلا تغادر كلمة المرور ولا بصمتها الكاملة الجهاز.
// إن تعذّر الوصول إلى الخدمة لا يُمنع المستخدم (يُكتفى بشروط القوة).

import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

/// الحد الأدنى لطول كلمة المرور الجديدة.
const int passwordMinLength = 12;

/// نص الشرط كما يظهر للمستخدم.
const String passwordRule = '$passwordMinLength حرفاً على الأقل، وفيها حروف وأرقام';

/// كلمة مرور قوية: الطول الأدنى، وحروف (عربية أو لاتينية)، وأرقام.
bool strongPassword(String p) =>
    p.length >= passwordMinLength && RegExp(r'[A-Za-z؀-ۿ]').hasMatch(p) && RegExp(r'\d').hasMatch(p);

/// البادئة واللاحقة من بصمة SHA-1 بالأحرف الكبيرة.
(String prefix, String suffix) pwnedParts(String password) {
  final h = sha1.convert(utf8.encode(password)).toString().toUpperCase();
  return (h.substring(0, 5), h.substring(5));
}

/// عدد مرات ظهور اللاحقة في ردّ الخدمة (صفر إن لم تظهر).
int pwnedCountIn(String body, String suffix) {
  for (final line in const LineSplitter().convert(body)) {
    final i = line.indexOf(':');
    if (i < 0) continue;
    if (line.substring(0, i).trim().toUpperCase() == suffix) return int.tryParse(line.substring(i + 1).trim()) ?? 1;
  }
  return 0;
}

/// كم مرة ظهرت كلمة المرور في التسريبات المعروفة؛ null إن تعذّر الفحص.
Future<int?> pwnedCount(String password, {http.Client? client}) async {
  final (prefix, suffix) = pwnedParts(password);
  final c = client ?? http.Client();
  try {
    final r = await c
        .get(Uri.parse('https://api.pwnedpasswords.com/range/$prefix'), headers: const {'Add-Padding': 'true'})
        .timeout(const Duration(seconds: 6));
    if (r.statusCode != 200) return null;
    return pwnedCountIn(r.body, suffix);
  } catch (_) {
    return null;
  } finally {
    if (client == null) c.close();
  }
}

/// رسالة الرفض إن كانت الكلمة ضعيفة أو مسرَّبة، وإلا null.
Future<String?> passwordProblem(String password, {http.Client? client}) async {
  if (!strongPassword(password)) return 'كلمة المرور $passwordRule.';
  final n = await pwnedCount(password, client: client);
  if (n != null && n > 0) {
    return 'كلمة المرور هذه ظهرت في تسريبات بيانات معروفة، فيسهل تخمينها. اختر كلمة أخرى لم تستعملها في مكان آخر.';
  }
  return null;
}
