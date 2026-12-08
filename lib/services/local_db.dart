import 'dart:math';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';

class LocalDB {
  static final LocalDB instance = LocalDB._();
  LocalDB._();
  Database? _db;

  Future<void> init() async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, 'studyspark_local.db');
    _db = await openDatabase(
      path,
      version: 3,
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          // معرّف الرسالة القادمة من السحابة لمنع تكرارها
          await db.execute('ALTER TABLE messages ADD COLUMN remote_id TEXT');
          await db.execute(
              'CREATE UNIQUE INDEX IF NOT EXISTS idx_messages_remote ON messages(remote_id)');
        }
        if (oldVersion < 3) {
          await _createResultsTable(db);
        }
      },
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE users (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            unique_code TEXT UNIQUE NOT NULL,
            name TEXT NOT NULL,
            email TEXT UNIQUE NOT NULL,
            password TEXT NOT NULL,
            cover_path TEXT,
            api_key TEXT,
            model TEXT DEFAULT 'gemini-2.5-flash',
            is_logged_in INTEGER DEFAULT 1
          )
        ''');

        await db.execute('''
          CREATE TABLE contents (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            title TEXT NOT NULL,
            source_type TEXT NOT NULL,
            raw_text TEXT NOT NULL,
            summary TEXT,
            created_at TEXT NOT NULL
          )
        ''');

        await db.execute('''
          CREATE TABLE schedule (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            subject TEXT NOT NULL,
            day_name TEXT NOT NULL,
            start_time TEXT NOT NULL,
            duration_mins INTEGER NOT NULL,
            priority TEXT DEFAULT 'عالية'
          )
        ''');

        await db.execute('''
          CREATE TABLE friends (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            friend_code TEXT UNIQUE NOT NULL,
            friend_name TEXT NOT NULL,
            status TEXT DEFAULT 'متصل'
          )
        ''');

        await db.execute('''
          CREATE TABLE messages (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            friend_code TEXT NOT NULL,
            sender_code TEXT NOT NULL,
            body TEXT NOT NULL,
            msg_type TEXT DEFAULT 'text',
            challenge_payload TEXT,
            created_at TEXT NOT NULL,
            remote_id TEXT
          )
        ''');
        await db.execute(
            'CREATE UNIQUE INDEX IF NOT EXISTS idx_messages_remote ON messages(remote_id)');

        await db.execute('''
          CREATE TABLE challenges (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            challenge_code TEXT UNIQUE NOT NULL,
            title TEXT NOT NULL,
            quiz_json TEXT NOT NULL,
            my_score INTEGER DEFAULT 0,
            opponent_code TEXT,
            opponent_score INTEGER DEFAULT 0,
            status TEXT DEFAULT 'pending'
          )
        ''');
        await _createResultsTable(db);
      },
    );
  }

  static Future<void> _createResultsTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS results (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        content_id INTEGER NOT NULL,
        kind TEXT NOT NULL,
        title TEXT NOT NULL,
        data TEXT NOT NULL,
        created_at TEXT NOT NULL
      )
    ''');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_results_content ON results(content_id, kind)');
  }

  // Results: كل ناتج (ملخص، اختبار، برومبت...) يُحفظ داخل زر الأداة ولا يُحذف إلا بيد المستخدم
  Future<int> saveResult(int contentId, String kind, String title, String data) async {
    return await _db!.insert('results', {
      'content_id': contentId,
      'kind': kind,
      'title': title,
      'data': data,
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  Future<List<Map<String, dynamic>>> getResults(int contentId, String kind) async {
    return await _db!.query(
      'results',
      where: 'content_id = ? AND kind = ?',
      whereArgs: [contentId, kind],
      orderBy: 'id DESC',
    );
  }

  Future<void> updateResult(int id, String data) async {
    await _db!.update('results', {'data': data}, where: 'id = ?', whereArgs: [id]);
  }

  Future<void> deleteResult(int id) async {
    await _db!.delete('results', where: 'id = ?', whereArgs: [id]);
  }

  String _generateUniqueUserCode() {
    final rng = Random.secure();
    final numPart = 100000 + rng.nextInt(900000);
    final chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ';
    final prefix = '${chars[rng.nextInt(chars.length)]}${chars[rng.nextInt(chars.length)]}';
    return '$prefix-$numPart';
  }

  Future<Map<String, dynamic>> registerUser({
    required String name,
    required String email,
    required String password,
    String? coverPath,
  }) async {
    await _db!.update('users', {'is_logged_in': 0});
    String code = _generateUniqueUserCode();
    final existing = await _db!.query('users', where: 'unique_code = ?', whereArgs: [code]);
    if (existing.isNotEmpty) {
      code = _generateUniqueUserCode();
    }
    final id = await _db!.insert('users', {
      'unique_code': code,
      'name': name,
      'email': email,
      'password': password,
      'cover_path': coverPath ?? '',
      'api_key': '',
      'model': 'gemini-2.5-flash',
      'is_logged_in': 1,
    });
    return (await _db!.query('users', where: 'id = ?', whereArgs: [id])).first;
  }

  Future<Map<String, dynamic>?> loginUser(String email, String password) async {
    final res = await _db!.query(
      'users',
      where: 'email = ? AND password = ?',
      whereArgs: [email, password],
    );
    if (res.isEmpty) return null;
    await _db!.update('users', {'is_logged_in': 0});
    await _db!.update('users', {'is_logged_in': 1}, where: 'id = ?', whereArgs: [res.first['id']]);
    return res.first;
  }

  Future<Map<String, dynamic>?> getCurrentUser() async {
    final res = await _db!.query('users', where: 'is_logged_in = 1', limit: 1);
    return res.isEmpty ? null : res.first;
  }

  Future<void> updateUserConfig({String? apiKey, String? model, String? coverPath}) async {
    final user = await getCurrentUser();
    if (user == null) return;
    final updates = <String, dynamic>{};
    if (apiKey != null) updates['api_key'] = apiKey;
    if (model != null) updates['model'] = model;
    if (coverPath != null) updates['cover_path'] = coverPath;
    if (updates.isNotEmpty) {
      await _db!.update('users', updates, where: 'id = ?', whereArgs: [user['id']]);
    }
  }

  Future<void> logout() async {
    await _db!.update('users', {'is_logged_in': 0});
  }

  // Contents
  Future<int> saveContent(String title, String sourceType, String rawText, {String? summary}) async {
    return await _db!.insert('contents', {
      'title': title,
      'source_type': sourceType,
      'raw_text': rawText,
      'summary': summary ?? '',
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  Future<List<Map<String, dynamic>>> getAllContents() async {
    return await _db!.query('contents', orderBy: 'id DESC');
  }

  // Schedule
  Future<void> addScheduleItem(String subject, String day, String time, int mins, String priority) async {
    await _db!.insert('schedule', {
      'subject': subject,
      'day_name': day,
      'start_time': time,
      'duration_mins': mins,
      'priority': priority,
    });
  }

  Future<List<Map<String, dynamic>>> getSchedule() async {
    return await _db!.query('schedule', orderBy: 'id DESC');
  }

  Future<void> deleteScheduleItem(int id) async {
    await _db!.delete('schedule', where: 'id = ?', whereArgs: [id]);
  }

  // Friends & Chat
  Future<void> addFriend(String code, String name) async {
    await _db!.insert(
      'friends',
      {'friend_code': code.trim().toUpperCase(), 'friend_name': name.trim(), 'status': 'متصل'},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<Map<String, dynamic>>> getFriends() async {
    return await _db!.query('friends', orderBy: 'id DESC');
  }

  Future<Map<String, dynamic>?> getFriendByCode(String code) async {
    final res = await _db!.query(
      'friends',
      where: 'friend_code = ?',
      whereArgs: [code.trim().toUpperCase()],
      limit: 1,
    );
    return res.isEmpty ? null : res.first;
  }

  /// حفظ رسالة وصلت من السحابة. تتجاهل الرسالة لو كانت محفوظة من قبل (نفس remote_id).
  Future<void> receiveRemoteMessage({
    required String remoteId,
    required String fromCode,
    required String body,
    String msgType = 'text',
    String? challengePayload,
    String? createdAt,
  }) async {
    await _db!.insert(
      'messages',
      {
        'friend_code': fromCode,
        'sender_code': fromCode,
        'body': body,
        'msg_type': msgType,
        'challenge_payload': challengePayload ?? '',
        'created_at': createdAt ?? DateTime.now().toIso8601String(),
        'remote_id': remoteId,
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  Future<void> sendMessage({
    required String friendCode,
    required String senderCode,
    required String body,
    String msgType = 'text',
    String? challengePayload,
  }) async {
    await _db!.insert('messages', {
      'friend_code': friendCode,
      'sender_code': senderCode,
      'body': body,
      'msg_type': msgType,
      'challenge_payload': challengePayload ?? '',
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  Future<List<Map<String, dynamic>>> getMessages(String friendCode) async {
    return await _db!.query(
      'messages',
      where: 'friend_code = ?',
      whereArgs: [friendCode],
      orderBy: 'id ASC',
    );
  }

  // Challenges
  Future<void> saveChallenge(
    String code,
    String title,
    String quizJson,
    int myScore,
    String opponentCode, {
    String status = 'sent',
  }) async {
    await _db!.insert(
      'challenges',
      {
        'challenge_code': code,
        'title': title,
        'quiz_json': quizJson,
        'my_score': myScore,
        'opponent_code': opponentCode,
        'opponent_score': 0,
        'status': status,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<Map<String, dynamic>>> getChallenges() async {
    return await _db!.query('challenges', orderBy: 'id DESC');
  }

  Future<void> updateChallenge(String code, {int? myScore, int? opponentScore, String? status}) async {
    final u = <String, dynamic>{};
    if (myScore != null) u['my_score'] = myScore;
    if (opponentScore != null) u['opponent_score'] = opponentScore;
    if (status != null) u['status'] = status;
    if (u.isEmpty) return;
    await _db!.update('challenges', u, where: 'challenge_code = ?', whereArgs: [code]);
  }

  Future<void> deleteContent(int id) async {
    await _db!.delete('contents', where: 'id = ?', whereArgs: [id]);
    await _db!.delete('results', where: 'content_id = ?', whereArgs: [id]);
  }

  Future<void> clearSchedule() async {
    await _db!.delete('schedule');
  }
}
