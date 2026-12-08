import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'local_db.dart';

/// رسالة جديدة وصلت (تُستخدم لعرض إشعار)
class IncomingNote {
  final int id;
  final String fromName;
  final String body;
  const IncomingNote(this.id, this.fromName, this.body);
}

/// خدمة الشات والتحديات الأونلاين بين الأصدقاء (Firebase Realtime Database عبر REST).
///
/// الرابط يُمرَّر وقت البناء:
///   flutter build apk --release --dart-define=CLOUD_URL=https://اسم-مشروعك-default-rtdb.firebaseio.com
/// أو يمكنك تغيير القيمة الافتراضية أدناه مباشرة.
///
/// هيكل البيانات في السحابة:
///   users/{CODE}          -> {code, name}
///   avatars/{CODE}        -> صورة المستخدم (base64 مصغّرة) تظهر لكل أصدقائه
///   verified/{CODE}       -> true  (التوثيق: يضيفه المطوّر يدويًا من لوحة Firebase)
///   comments/{pushId}     -> {code, name, text, ts}  (تظهر لكل المستخدمين)
///   inbox/{CODE}/{pushId} -> {from, body, type, payload, ts, ...}
/// المرسل يضيف الرسالة في صندوق وارد المستلم، والمستلم يسحبها كل ثوانٍ قليلة،
/// يحفظها على جهازه، ثم يحذفها من السحابة.
class OnlineSyncService {
  static const String _rawUrl = String.fromEnvironment(
    'CLOUD_URL',
    defaultValue: 'https://YOUR-FIREBASE-OR-SUPABASE-URL.firebaseio.com',
  );

  static String get cloudBaseUrl => _rawUrl.trim().replaceAll(RegExp(r'/+$'), '');

  static bool get isConfigured =>
      cloudBaseUrl.startsWith('https://') && !cloudBaseUrl.contains('YOUR-');

  static const Duration _timeout = Duration(seconds: 15);
  static const Duration _pollEvery = Duration(seconds: 3);

  /// صيغة كود المستخدم: حرفان إنجليزيان ثم شرطة ثم 6 أرقام (مثال: AB-492011)
  static final RegExp codePattern = RegExp(r'^[A-Z]{2}-\d{6}$');

  /// يزيد كلما وصلت رسائل/أصدقاء/تحديات جديدة. الشاشات تستمع إليه لتحديث نفسها.
  static final ValueNotifier<int> changes = ValueNotifier<int>(0);

  static Timer? _timer;
  static bool _polling = false;
  static String? _myCode;

  /// يُستدعى بالرسائل الجديدة (تستخدمه خدمة الخلفية لإظهار إشعارات)
  static Future<void> Function(List<IncomingNote> notes)? onIncoming;

  /// لخدمة الخلفية: تحديد المستخدم بدون تشغيل المؤقت
  static void attach(String code) {
    _myCode = code;
  }

  /// يحفظ هوية المستخدم لتقرأها خدمة الإشعارات في الخلفية
  static Future<void> rememberIdentity(String code, String name) async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString('my_code', code);
      await p.setString('my_name', name);
    } catch (_) {}
  }

  static Future<void> clearIdentity() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.remove('my_code');
      await p.remove('my_name');
    } catch (_) {}
  }

  static Uri _uri(String path) => Uri.parse('$cloudBaseUrl/$path.json');

  // ---------------------------------------------------------------- الملف الشخصي

  /// يسجّل المستخدم في السحابة إن لم يكن مسجلاً. لا يرمي أخطاء؛ يرجع false عند الفشل.
  static Future<bool> registerOnlineProfile({
    required String uniqueCode,
    required String name,
  }) async {
    if (!isConfigured) return false;
    try {
      final existing = await http.get(_uri('users/$uniqueCode')).timeout(_timeout);
      if (existing.statusCode == 200 && existing.body != 'null') return true;
      final res = await http
          .put(
            _uri('users/$uniqueCode'),
            body: jsonEncode({'code': uniqueCode, 'name': name}),
          )
          .timeout(_timeout);
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  /// يرجع بيانات المستخدم أو null إذا الكود غير موجود. يرمي Exception عند مشكلة اتصال.
  static Future<Map<String, dynamic>?> lookupUserByCode(String code) async {
    if (!isConfigured) return null;
    final res =
        await http.get(_uri('users/${code.trim().toUpperCase()}')).timeout(_timeout);
    if (res.statusCode != 200) {
      throw Exception('تعذر الاتصال بالسيرفر (${res.statusCode})');
    }
    if (res.body == 'null') return null;
    final decoded = jsonDecode(res.body);
    return decoded is Map ? Map<String, dynamic>.from(decoded) : null;
  }

  // ---------------------------------------------------------------- الإرسال

  /// يرسل رسالة إلى صندوق وارد المستلم. يرمي Exception عند الفشل.
  static Future<void> pushMessage({
    required String toCode,
    required String fromCode,
    required String body,
    String type = 'text',
    String? payload,
    String? challengeCode,
    String? title,
  }) async {
    if (!isConfigured) return;
    final res = await http
        .post(
          _uri('inbox/${toCode.trim().toUpperCase()}'),
          body: jsonEncode({
            'from': fromCode,
            'body': body,
            'type': type,
            'payload': payload ?? '',
            'challenge_code': challengeCode ?? '',
            'title': title ?? '',
            'ts': DateTime.now().toUtc().toIso8601String(),
          }),
        )
        .timeout(_timeout);
    if (res.statusCode != 200) {
      throw Exception('فشل إرسال الرسالة (${res.statusCode})');
    }
  }

  // ---------------------------------------------------------------- الاستقبال

  /// يبدأ الاستقبال الدوري لصندوق وارد هذا المستخدم.
  static void start(String myCode, String myName) {
    if (!isConfigured) return;
    if (_myCode == myCode && _timer != null) return;
    stop();
    _myCode = myCode;
    rememberIdentity(myCode, myName);
    registerOnlineProfile(uniqueCode: myCode, name: myName);
    pollOnce();
    _timer = Timer.periodic(_pollEvery, (_) => pollOnce());
  }

  static void stop() {
    _timer?.cancel();
    _timer = null;
    _myCode = null;
  }

  /// يسحب الرسائل الجديدة مرة واحدة (يُستدعى تلقائياً، ويمكن استدعاؤه عند فتح التطبيق).
  static Future<void> pollOnce() async {
    final me = _myCode;
    if (me == null || _polling) return;
    _polling = true;
    try {
      final res = await http.get(_uri('inbox/$me')).timeout(_timeout);
      if (res.statusCode != 200 || res.body == 'null') return;
      final decoded = jsonDecode(res.body);
      if (decoded is! Map) return;

      var changed = false;
      final notes = <IncomingNote>[];
      for (final entry in decoded.entries) {
        final key = entry.key.toString();
        final msg = entry.value;
        try {
          if (msg is Map) {
            final note = await _storeIncoming(key, msg);
            if (note != null) {
              changed = true;
              notes.add(note);
            }
          }
          // نحذف الرسالة من السحابة بعد حفظها (أو إذا كانت تالفة)
          await http.delete(_uri('inbox/$me/$key')).timeout(_timeout);
        } catch (_) {
          // لو فشل الحفظ/الحذف نترك الرسالة ونحاول في الدورة القادمة
          // (remote_id يمنع التكرار لو اتحفظت مرتين)
        }
      }
      if (changed) changes.value++;
      if (notes.isNotEmpty && onIncoming != null) {
        try {
          await onIncoming!(notes);
        } catch (_) {}
      }
    } catch (_) {
      // مفيش إنترنت أو السيرفر مش متاح — نحاول لاحقاً
    } finally {
      _polling = false;
    }
  }

  static Future<IncomingNote?> _storeIncoming(String key, Map msg) async {
    final from = (msg['from'] ?? '').toString().toUpperCase();
    if (!codePattern.hasMatch(from)) return null;

    // مرسل جديد غير موجود في قائمة الأصدقاء: نضيفه تلقائياً باسمه من السحابة
    if (await LocalDB.instance.getFriendByCode(from) == null) {
      var name = from;
      try {
        final profile = await lookupUserByCode(from);
        final n = (profile?['name'] ?? '').toString().trim();
        if (n.isNotEmpty) name = n;
      } catch (_) {}
      await LocalDB.instance.addFriend(from, name);
    }

    final type = (msg['type'] ?? 'text').toString();
    final payload = (msg['payload'] ?? '').toString();
    final friend = await LocalDB.instance.getFriendByCode(from);
    final fromName = (friend?['friend_name'] ?? from).toString();

    await LocalDB.instance.receiveRemoteMessage(
      remoteId: key,
      fromCode: from,
      body: (msg['body'] ?? '').toString(),
      msgType: type,
      challengePayload: payload,
      createdAt: (msg['ts'] ?? '').toString().isEmpty ? null : msg['ts'].toString(),
    );

    final challengeCode = (msg['challenge_code'] ?? '').toString();
    if (type == 'challenge' && challengeCode.isNotEmpty && payload.isNotEmpty) {
      final title = (msg['title'] ?? '').toString();
      await LocalDB.instance.saveChallenge(
        challengeCode,
        title.isEmpty ? 'تحدي من صديق' : title,
        payload,
        0,
        from,
        status: 'received',
      );
    }
    if (type == 'challenge_result' && challengeCode.isNotEmpty) {
      final score = int.tryParse(payload) ?? 0;
      await LocalDB.instance.updateChallenge(challengeCode, opponentScore: score, status: 'done');
    }
    return IncomingNote(
      key.hashCode & 0x7fffffff,
      fromName,
      (msg['body'] ?? '').toString(),
    );
  }

  // ---------------------------------------------------------------- الصور والتوثيق

  static final Map<String, Map<String, dynamic>> _profileCache = {};
  static final Map<String, DateTime> _profileTime = {};

  /// يرفع صورة المستخدم (base64) لتظهر لكل أصدقائه. يرجع false عند الفشل.
  static Future<bool> uploadAvatar(String code, String base64Jpeg) async {
    if (!isConfigured) return false;
    try {
      final res = await http
          .put(_uri('avatars/${code.toUpperCase()}'), body: jsonEncode(base64Jpeg))
          .timeout(const Duration(seconds: 30));
      _profileCache.remove(code.toUpperCase());
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  /// صورة المستخدم وحالة توثيقه (مع تخزين مؤقت 3 دقائق). لا ترمي أخطاء.
  static Future<Map<String, dynamic>> profileWithAvatar(String code, {bool force = false}) async {
    final c = code.trim().toUpperCase();
    final t = _profileTime[c];
    if (!force && t != null && DateTime.now().difference(t).inMinutes < 3 && _profileCache[c] != null) {
      return _profileCache[c]!;
    }
    final out = <String, dynamic>{'avatar': null, 'verified': false};
    if (!isConfigured) return out;
    try {
      final r = await Future.wait([
        http.get(_uri('avatars/$c')).timeout(_timeout),
        http.get(_uri('verified/$c')).timeout(_timeout),
      ]);
      if (r[0].statusCode == 200 && r[0].body != 'null') {
        final d = jsonDecode(r[0].body);
        if (d is String && d.isNotEmpty) out['avatar'] = d;
      }
      if (r[1].statusCode == 200 && r[1].body.trim() == 'true') out['verified'] = true;
      _profileCache[c] = out;
      _profileTime[c] = DateTime.now();
    } catch (_) {}
    return out;
  }

  // ---------------------------------------------------------------- التعليقات

  /// آخر 100 تعليق (الأقدم أولاً)
  static Future<List<Map<String, dynamic>>> fetchComments() async {
    final uri = _uri('comments').replace(queryParameters: {
      'orderBy': '"\$key"',
      'limitToLast': '100',
    });
    final res = await http.get(uri).timeout(_timeout);
    if (res.statusCode != 200) throw Exception('comments ${res.statusCode}');
    if (res.body == 'null') return [];
    final d = jsonDecode(res.body);
    if (d is! Map) return [];
    final list = <Map<String, dynamic>>[];
    for (final e in d.entries) {
      final v = e.value;
      if (v is Map && v['text'] != null) {
        list.add({
          'id': e.key.toString(),
          'code': (v['code'] ?? '').toString(),
          'name': (v['name'] ?? '').toString(),
          'text': v['text'].toString(),
          'ts': (v['ts'] ?? '').toString(),
        });
      }
    }
    list.sort((a, b) => a['ts'].toString().compareTo(b['ts'].toString()));
    return list;
  }

  static Future<void> postComment({
    required String code,
    required String name,
    required String text,
  }) async {
    if (!isConfigured) throw Exception('offline');
    final res = await http
        .post(
          _uri('comments'),
          body: jsonEncode({
            'code': code,
            'name': name,
            'text': text,
            'ts': DateTime.now().toUtc().toIso8601String(),
          }),
        )
        .timeout(_timeout);
    if (res.statusCode != 200) throw Exception('comment ${res.statusCode}');
  }
}
