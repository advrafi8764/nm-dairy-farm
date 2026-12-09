import 'package:flutter/material.dart';
import 'breeding.dart';
import 'ideal_feed.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'dart:async';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart' as p;
import 'package:intl/intl.dart';
import 'package:file_picker/file_picker.dart';
import 'package:share_plus/share_plus.dart';
import 'package:cross_file/cross_file.dart';
import 'dart:math';
import 'dart:io';
import 'dart:convert';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await FarmDatabase.instance.database;
  runApp(const NMDairyFarmApp());
}

class NMDairyFarmApp extends StatelessWidget {
  const NMDairyFarmApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'NM Dairy Farm',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.green),
        useMaterial3: true,
        fontFamily: 'Roboto',
      ),
      home: const HomePage(),
    );
  }
}

String newSyncKey() {
  final random = Random.secure();
  final suffix = List<int>.generate(16, (_) => random.nextInt(256))
      .map((v) => v.toRadixString(16).padLeft(2, '0')).join();
  return '${DateTime.now().microsecondsSinceEpoch}-$suffix';
}

bool _incomingRecordIsNewer(Map<String, Object?> incoming, Map<String, Object?> existing) {
  final incomingText = (incoming['updatedAt'] ?? incoming['createdAt'])?.toString();
  final existingText = (existing['updatedAt'] ?? existing['createdAt'])?.toString();
  final incomingDate = DateTime.tryParse(incomingText ?? '');
  final existingDate = DateTime.tryParse(existingText ?? '');
  if (incomingDate == null) return false;
  if (existingDate == null) return true;
  return incomingDate.isAfter(existingDate);
}

class FarmDatabase {
  FarmDatabase._();
  static final FarmDatabase instance = FarmDatabase._();
  Database? _db;

  Future<Database> get database async {
    if (_db != null) return _db!;
    final dbPath = p.join(await getDatabasesPath(), 'nm_dairy_farm.db');
    _db = await openDatabase(
      dbPath,
      version: 11,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE animals(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            tag TEXT NOT NULL,
            name TEXT,
            breed TEXT,
            sex TEXT,
            birthDate TEXT,
            notes TEXT,
            createdAt TEXT NOT NULL,
            updatedAt TEXT,
            syncKey TEXT
          )
        ''');
        await _createWeightTable(db);
        await _createFeedTable(db);
        await _createMilkTable(db);
        await _createHealthTable(db);
        await _createFinanceTable(db);
        await _createAiQueueTable(db);
        await _createBreedingTable(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) await _createWeightTable(db);
        if (oldVersion < 3) await _createFeedTable(db);
        if (oldVersion < 4) await _createMilkTable(db);
        if (oldVersion < 5) await _createHealthTable(db);
        if (oldVersion < 6) await _createFinanceTable(db);
        if (oldVersion < 7) await _upgradeSyncKeys(db);
        if (oldVersion < 8) await _upgradeUpdatedAt(db);
        if (oldVersion < 9) await _createAiQueueTable(db);
        if (oldVersion < 10) await _createBreedingTable(db);
        if (oldVersion < 11) await _upgradeHealthMedicineFields(db);
      },
    );
    return _db!;
  }

  Future<void> _upgradeSyncKeys(DatabaseExecutor db) async {
    const tables = ['animals', 'weight_records', 'feed_records',
      'milk_records', 'health_records', 'finance_records'];
    for (final table in tables) {
      final columns = await db.rawQuery('PRAGMA table_info($table)');
      final hasSyncKey = columns.any((column) => column['name'] == 'syncKey');
      if (!hasSyncKey) {
        await db.execute('ALTER TABLE $table ADD COLUMN syncKey TEXT');
      }
      final rows = await db.query(table, columns: ['id', 'syncKey']);
      for (final row in rows) {
        if (row['syncKey'] == null || (row['syncKey'] as String).isEmpty) {
          await db.update(table, {'syncKey': newSyncKey()},
              where: 'id = ?', whereArgs: [row['id']]);
        }
      }
      await db.execute('CREATE UNIQUE INDEX IF NOT EXISTS idx_${table}_syncKey ON $table(syncKey)');
    }
  }

  Future<void> _upgradeUpdatedAt(DatabaseExecutor db) async {
    const tables = ['animals', 'weight_records', 'feed_records',
      'milk_records', 'health_records', 'finance_records'];
    for (final table in tables) {
      final columns = await db.rawQuery('PRAGMA table_info($table)');
      final hasUpdatedAt = columns.any((column) => column['name'] == 'updatedAt');
      if (!hasUpdatedAt) {
        await db.execute('ALTER TABLE $table ADD COLUMN updatedAt TEXT');
      }
      await db.rawUpdate(
        "UPDATE $table SET updatedAt = COALESCE(createdAt, ?) WHERE updatedAt IS NULL OR updatedAt = ''",
        [DateTime.now().toIso8601String()],
      );
    }
  }

  Future<void> _createWeightTable(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS weight_records(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        animalId INTEGER NOT NULL,
        weight REAL NOT NULL,
        weightDate TEXT NOT NULL,
        notes TEXT,
        createdAt TEXT NOT NULL,
            updatedAt TEXT,
            syncKey TEXT
      )
    ''');
  }

  Future<void> _createFeedTable(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS feed_records(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        feedName TEXT NOT NULL,
        quantityKg REAL NOT NULL,
        cost REAL NOT NULL DEFAULT 0,
        feedDate TEXT NOT NULL,
        notes TEXT,
        createdAt TEXT NOT NULL,
            updatedAt TEXT,
            syncKey TEXT
      )
    ''');
  }

  Future<void> _createMilkTable(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS milk_records(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        animalId INTEGER NOT NULL,
        milkDate TEXT NOT NULL,
        morningLiters REAL NOT NULL DEFAULT 0,
        eveningLiters REAL NOT NULL DEFAULT 0,
        notes TEXT,
        createdAt TEXT NOT NULL,
            updatedAt TEXT,
            syncKey TEXT
      )
    ''');
  }

  Future<void> _createHealthTable(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS health_records(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        animalId INTEGER NOT NULL,
        recordType TEXT NOT NULL,
        recordDate TEXT NOT NULL,
        nextDate TEXT,
        title TEXT NOT NULL,
        details TEXT,
        cost REAL NOT NULL DEFAULT 0,
        createdAt TEXT NOT NULL,
            updatedAt TEXT,
            syncKey TEXT,
        dosage TEXT,
        duration TEXT,
        vetName TEXT
      )
    ''');
  }

  Future<void> _upgradeHealthMedicineFields(DatabaseExecutor db) async {
    final columns = await db.rawQuery('PRAGMA table_info(health_records)');
    final names = columns.map((c) => c['name']).toSet();
    if (!names.contains('dosage')) await db.execute('ALTER TABLE health_records ADD COLUMN dosage TEXT');
    if (!names.contains('duration')) await db.execute('ALTER TABLE health_records ADD COLUMN duration TEXT');
    if (!names.contains('vetName')) await db.execute('ALTER TABLE health_records ADD COLUMN vetName TEXT');
  }

  Future<void> _createFinanceTable(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS finance_records(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        entryType TEXT NOT NULL,
        category TEXT NOT NULL,
        amount REAL NOT NULL,
        entryDate TEXT NOT NULL,
        description TEXT,
        createdAt TEXT NOT NULL,
            updatedAt TEXT,
            syncKey TEXT
      )
    ''');
  }

  Future<Map<String, dynamic>> exportForSync() async {
    final db = await database;
    return db.transaction((txn) async {
      final animals = await txn.query('animals');
      final animalKeys = <int, String>{};
      for (final a in animals) {
        animalKeys[a['id'] as int] = (a['syncKey'] ?? '').toString();
      }
      Future<List<Map<String, Object?>>> children(String table) async {
        final rows = await txn.query(table);
        return rows.map((row) {
          final item = Map<String, Object?>.from(row);
          final animalId = item.remove('animalId');
          if (animalId != null) item['animalSyncKey'] = animalKeys[animalId as int];
          item.remove('id');
          return item;
        }).toList();
      }
      return {
        'format': 'nm-farm-sync-v1',
        'animals': animals.map((a) {
          final item = Map<String, Object?>.from(a)..remove('id');
          return item;
        }).toList(),
        'weight_records': await children('weight_records'),
        'feed_records': await children('feed_records'),
        'milk_records': await children('milk_records'),
        'health_records': await children('health_records'),
        'finance_records': await children('finance_records'),
        'breeding_records': await children('breeding_records'),
      };
    });
  }

  Future<int> importForSync(Map<String, dynamic> payload) async {
    if (payload['format'] != 'nm-farm-sync-v1') {
      throw const FormatException('অচেনা Sync ফাইল/ডেটা');
    }
    final db = await database;
    var changed = 0;
    await db.transaction((txn) async {
      final animalIdByKey = <String, int>{};
      final incomingAnimals = (payload['animals'] as List? ?? const []);
      for (final raw in incomingAnimals) {
        final row = Map<String, Object?>.from(raw as Map);
        final key = row['syncKey']?.toString();
        if (key == null || key.isEmpty) continue;
        row.remove('id');
        row['updatedAt'] ??= row['createdAt'] ?? DateTime.now().toIso8601String();
        final found = await txn.query('animals',
            where: 'syncKey = ?', whereArgs: [key], limit: 1);
        int localId;
        if (found.isEmpty) {
          localId = await txn.insert('animals', row);
          changed++;
        } else {
          localId = found.first['id'] as int;
          if (_incomingRecordIsNewer(row, found.first)) {
            await txn.update('animals', row,
                where: 'id = ?', whereArgs: [localId]);
            changed++;
          }
        }
        animalIdByKey[key] = localId;
      }

      Future<void> mergeChildren(String table) async {
        final incoming = (payload[table] as List? ?? const []);
        for (final raw in incoming) {
          final row = Map<String, Object?>.from(raw as Map);
          final key = row['syncKey']?.toString();
          if (key == null || key.isEmpty) continue;
          final animalKey = row.remove('animalSyncKey')?.toString();
          if (animalKey != null) {
            final localAnimalId = animalIdByKey[animalKey];
            if (localAnimalId == null) continue;
            row['animalId'] = localAnimalId;
          }
          row.remove('id');
          row['updatedAt'] ??= row['createdAt'] ?? DateTime.now().toIso8601String();
          final found = await txn.query(table,
              where: 'syncKey = ?', whereArgs: [key], limit: 1);
          if (found.isEmpty) {
            await txn.insert(table, row);
            changed++;
          } else if (_incomingRecordIsNewer(row, found.first)) {
            await txn.update(table, row,
                where: 'id = ?', whereArgs: [found.first['id']]);
            changed++;
          }
        }
      }

      await mergeChildren('weight_records');
      await mergeChildren('feed_records');
      await mergeChildren('milk_records');
      await mergeChildren('health_records');
      await mergeChildren('finance_records');
      await mergeChildren('breeding_records');
    });
    return changed;
  }


  Future<void> _createBreedingTable(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS breeding_records(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        animalId INTEGER NOT NULL,
        eventType TEXT NOT NULL,
        eventDate TEXT NOT NULL,
        result TEXT,
        details TEXT,
        semenCode TEXT,
        expectedCalvingDate TEXT,
        createdAt TEXT NOT NULL,
        updatedAt TEXT,
        syncKey TEXT
      )
    ''');
  }

  Future<void> _createAiQueueTable(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS pending_ai_requests(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        payload TEXT NOT NULL,
        createdAt TEXT NOT NULL,
        lastError TEXT
      )
    ''');
  }

  Future<int> queueAiRequest(Map<String, dynamic> payload, String error) async {
    final db = await database;
    return db.insert('pending_ai_requests', {
      'payload': jsonEncode(payload),
      'createdAt': DateTime.now().toIso8601String(),
      'lastError': error,
    });
  }

  Future<List<Map<String, Object?>>> getPendingAiRequests() async {
    final db = await database;
    return db.query('pending_ai_requests', orderBy: 'id ASC');
  }

  Future<void> deletePendingAiRequest(int id) async {
    final db = await database;
    await db.delete('pending_ai_requests', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> updatePendingAiError(int id, String error) async {
    final db = await database;
    await db.update('pending_ai_requests', {'lastError': error},
        where: 'id = ?', whereArgs: [id]);
  }

  Future<List<Map<String, Object?>>> getAnimals() async {
    final db = await database;
    return db.rawQuery('''
      SELECT animals.*,
        (SELECT weight FROM weight_records
          WHERE animalId = animals.id
          ORDER BY weightDate DESC, id DESC LIMIT 1) AS currentWeight,
        (SELECT weightDate FROM weight_records
          WHERE animalId = animals.id
          ORDER BY weightDate DESC, id DESC LIMIT 1) AS currentWeightDate
      FROM animals
      ORDER BY animals.id DESC
    ''');
  }

  Future<int> addAnimal({
    required String tag,
    required String name,
    required String breed,
    required String sex,
    required String birthDate,
    required String notes,
    double? initialWeight,
  }) async {
    final db = await database;
    return db.transaction((txn) async {
      final animalId = await txn.insert('animals', {
        'tag': tag,
        'name': name,
        'breed': breed,
        'sex': sex,
        'birthDate': birthDate,
        'notes': notes,
        'createdAt': DateTime.now().toIso8601String(),
        'updatedAt': DateTime.now().toIso8601String(),
          'syncKey': newSyncKey(),
      });
      if (initialWeight != null) {
        final today = DateFormat('yyyy-MM-dd').format(DateTime.now());
        await txn.insert('weight_records', {
          'animalId': animalId,
          'weight': initialWeight,
          'weightDate': today,
          'notes': 'গরুর তথ্য যোগ করার সময়ের প্রাথমিক ওজন',
          'createdAt': DateTime.now().toIso8601String(),
        'updatedAt': DateTime.now().toIso8601String(),
          'syncKey': newSyncKey(),
        });
      }
      return animalId;
    });
  }

  Future<List<Map<String, Object?>>> getWeightRecords(int animalId) async {
    final db = await database;
    return db.query(
      'weight_records',
      where: 'animalId = ?',
      whereArgs: [animalId],
      orderBy: 'weightDate DESC, id DESC',
    );
  }

  Future<void> addWeightRecord({
    required int animalId,
    required double weight,
    required String weightDate,
    required String notes,
  }) async {
    final db = await database;
    await db.insert('weight_records', {
      'animalId': animalId,
      'weight': weight,
      'weightDate': weightDate,
      'notes': notes,
      'createdAt': DateTime.now().toIso8601String(),
        'updatedAt': DateTime.now().toIso8601String(),
          'syncKey': newSyncKey(),
    });
  }

  Future<void> deleteWeightRecord(int id) async {
    final db = await database;
    await db.delete('weight_records', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> deleteAnimal(int id) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete('weight_records', where: 'animalId = ?', whereArgs: [id]);
      await txn.delete('animals', where: 'id = ?', whereArgs: [id]);
    });
  }
}

class LocalSyncPage extends StatefulWidget {
 const LocalSyncPage({super.key});
 @override State<LocalSyncPage> createState()=>_LocalSyncPageState();
}
class _LocalSyncPageState extends State<LocalSyncPage>{
 HttpServer? server; final ip=TextEditingController(); final token=TextEditingController(); String sessionToken=''; String status='দুই ফোন একই Wi-Fi/হটস্পটে যুক্ত করুন।'; bool busy=false;
 @override void dispose(){server?.close(force:true);ip.dispose();token.dispose();super.dispose();}
 Future<void> startHost() async{
  setState(()=>busy=true);
  try{
   sessionToken=List<int>.generate(24, (_) => Random.secure().nextInt(256)).map((v)=>v.toRadixString(16).padLeft(2,'0')).join();
   server=await HttpServer.bind(InternetAddress.anyIPv4,8765);
   final nets=await NetworkInterface.list(type:InternetAddressType.IPv4);
   final ips=nets.expand((n)=>n.addresses).where((a)=>!a.isLoopback).map((a)=>a.address).toSet();
   setState(()=>status='প্রধান ফোনের IP:\n${ips.join('\n')}:8765\nPairing token:\n$sessionToken');
   server!.listen((req) async{
    req.response.headers.contentType=ContentType.json;
    try{
     if(req.method!='POST'||req.uri.path!='/sync') {req.response.statusCode=404;}
     else if(req.headers.value('X-NM-Sync-Token') != sessionToken) {req.response.statusCode=401;req.response.write(jsonEncode({'error':'ভুল pairing token'}));}
     else{
      final body=await utf8.decoder.bind(req).join();
      await FarmDatabase.instance.importForSync(jsonDecode(body) as Map<String,dynamic>);
      req.response.write(jsonEncode(await FarmDatabase.instance.exportForSync()));
     }
    }catch(e){req.response.statusCode=400;req.response.write(jsonEncode({'error':'$e'}));}
    await req.response.close();
   });
  }catch(e){setState(()=>status='Server চালু হয়নি: $e');}
  finally{if(mounted)setState(()=>busy=false);}
 }
 Future<void> createBackup() async {
  if (busy) return;
  setState(() => busy = true);
  try {
   final payload = await FarmDatabase.instance.exportForSync();
   final jsonText = const JsonEncoder.withIndent('  ').convert({
    'backupVersion': 1, 'app': 'NM Farm Management',
    'createdAt': DateTime.now().toIso8601String(), 'data': payload,
   });
   final dbDir = await getDatabasesPath();
   final stamp = DateFormat('yyyyMMdd_HHmmss').format(DateTime.now());
   final file = File(p.join(dbDir, 'NM-Farm-Backup-$stamp.json'));
   await file.writeAsString(jsonText, flush: true);
   await Share.shareXFiles([XFile(file.path)], text: 'NM Farm Management data backup');
   if (mounted) setState(() => status = 'ব্যাকআপ তৈরি হয়েছে। Share মেনু থেকে Google Drive, email বা Files-এ সংরক্ষণ করুন।');
  } catch (e) {
   if (mounted) setState(() => status = 'ব্যাকআপ তৈরি হয়নি: $e');
  } finally {
   if (mounted) setState(() => busy = false);
  }
 }

 Future<void> restoreBackup() async {
  if (busy) return;
  try {
   final picked = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['json'], withData: true);
   if (picked == null || picked.files.isEmpty) return;
   final bytes = picked.files.single.bytes;
   if (bytes == null) throw const FormatException('ফাইল পড়া যায়নি। আবার নির্বাচন করুন।');
   final decoded = jsonDecode(utf8.decode(bytes));
   if (decoded is! Map || decoded['data'] is! Map ||
       (decoded['data'] as Map)['format'] != 'nm-farm-sync-v1') {
    throw const FormatException('এটি NM Farm-এর বৈধ ব্যাকআপ ফাইল নয়।');
   }
   if (!mounted) return;
   final yes = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
    title: const Text('ব্যাকআপ Restore করবেন?'),
    content: const Text('ব্যাকআপের তথ্য বর্তমান তথ্যের সঙ্গে মিলিয়ে যোগ হবে। বর্তমান রেকর্ড সরাসরি মুছে ফেলা হবে না। Restore করার আগে নতুন ব্যাকআপ রাখুন।'),
    actions: [
     TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('বাতিল')),
     FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Restore করুন')),
    ],
   ));
   if (yes != true || !mounted) return;
   setState(() { busy = true; status = 'ব্যাকআপ Restore হচ্ছে...'; });
   final count = await FarmDatabase.instance.importForSync(Map<String, dynamic>.from(decoded['data'] as Map));
   if (mounted) setState(() => status = 'Restore সম্পন্ন। নতুন/আপডেট হওয়া রেকর্ড: $count টি।');
  } catch (e) {
   if (mounted) setState(() => status = 'Restore হয়নি: $e');
  } finally {
   if (mounted) setState(() => busy = false);
  }
 }
 Future<void> sync() async{
  if(ip.text.trim().isEmpty||token.text.trim().isEmpty||busy)return;
  setState(()=>busy=true); HttpClient? client;
  try{
   client=HttpClient()..connectionTimeout=const Duration(seconds:8);
   final req=await client.post(ip.text.trim(),8765,'/sync');
   req.headers.contentType=ContentType.json;
   req.headers.set('X-NM-Sync-Token',token.text.trim());
   req.write(jsonEncode(await FarmDatabase.instance.exportForSync()));
   final res=await req.close().timeout(const Duration(seconds:20));
   final body=await res.transform(utf8.decoder).join();
   if(res.statusCode!=200)throw Exception(body);
   final n=await FarmDatabase.instance.importForSync(jsonDecode(body) as Map<String,dynamic>);
   setState(()=>status='Sync সম্পন্ন। নতুন রেকর্ড: $n');
  }catch(e){setState(()=>status='Sync হয়নি: $e');}
  finally{client?.close(force:true);if(mounted)setState(()=>busy=false);}
 }
 @override Widget build(BuildContext context)=>Scaffold(
  appBar:AppBar(title:const Text('Wi-Fi / Hotspot Sync')),
  body:ListView(padding:const EdgeInsets.all(16),children:[
   const Text('১) প্রথম ফোনে Server চালু করুন। ২) দ্বিতীয় ফোনে একই Wi-Fi/হটস্পট ব্যবহার করে প্রথম ফোনের IP লিখুন। ৩) Sync চাপুন।'),
   const SizedBox(height:16),
   const Divider(),
   const Text('ডেটা Backup ও Restore', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
   const SizedBox(height:8),
   FilledButton.icon(onPressed:busy?null:createBackup,icon:const Icon(Icons.backup),label:const Text('Backup তৈরি ও Share করুন')),
   const SizedBox(height:8),
   OutlinedButton.icon(onPressed:busy?null:restoreBackup,icon:const Icon(Icons.settings_backup_restore),label:const Text('Backup ফাইল থেকে Restore করুন')),
   const SizedBox(height:16),
   FilledButton.icon(onPressed:busy?null:startHost,icon:const Icon(Icons.wifi_tethering),label:const Text('এই ফোনকে প্রধান Server করুন')),
   const SizedBox(height:16),
   TextField(controller:ip,decoration:const InputDecoration(labelText:'প্রধান ফোনের IP address',hintText:'192.168.1.5',border:OutlineInputBorder())),
   const SizedBox(height:8),
   TextField(controller:token,obscureText:true,decoration:const InputDecoration(labelText:'প্রধান ফোনের Pairing token',border:OutlineInputBorder())),
   const SizedBox(height:8),
   FilledButton.icon(onPressed:busy?null:sync,icon:const Icon(Icons.sync),label:const Text('অন্য ফোনের সঙ্গে Sync করুন')),
   if(busy) const LinearProgressIndicator(),
   const SizedBox(height:12),SelectableText(status),
   const SizedBox(height:16),
   const Text('সতর্কতা: এটি প্রাথমিক স্থানীয় নেটওয়ার্ক Sync। প্রথম পরীক্ষার আগে দুই ফোনের ডেটার ব্যাকআপ রাখুন। ইন্টারনেট/ক্লাউড Sync এতে নেই।'),
  ]));
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final pages = [
      const AnimalPage(),
      const FeedManagementPage(),
      const MilkManagementPage(),
      const HealthManagementPage(),
      const FinanceManagementPage(),
    ];
    return Scaffold(
      appBar: AppBar(
        title: const Text('NM Dairy Farm'),
        centerTitle: true,
        actions: [IconButton(tooltip: 'প্রজনন ও গর্ভধারণ', icon: const Icon(Icons.pets_outlined), onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const BreedingManagementPage()))), IconButton(tooltip: 'AI খামার বিশ্লেষণ', icon: const Icon(Icons.auto_awesome), onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const FarmAiPage()))), IconButton(tooltip: 'Wi-Fi Sync', icon: const Icon(Icons.sync), onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const LocalSyncPage())))],
      ),
      body: pages[_tab],
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (value) => setState(() => _tab = value),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.pets), label: 'গরু'),
          NavigationDestination(icon: Icon(Icons.grass), label: 'খাদ্য'),
          NavigationDestination(icon: Icon(Icons.water_drop), label: 'দুধ'),
          NavigationDestination(icon: Icon(Icons.medical_services), label: 'রেকর্ড'),
          NavigationDestination(icon: Icon(Icons.account_balance_wallet), label: 'আয়-ব্যয়'),
        ],
      ),
    );
  }
}

class AnimalPage extends StatefulWidget {
  const AnimalPage({super.key});
  @override
  State<AnimalPage> createState() => _AnimalPageState();
}

class _AnimalPageState extends State<AnimalPage> {
  late Future<List<Map<String, Object?>>> _animals;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  void _refresh() {
    _animals = FarmDatabase.instance.getAnimals();
  }

  Future<void> _openAddForm() async {
    final added = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => const AddAnimalPage()),
    );
    if (added == true && mounted) setState(_refresh);
  }

  Future<void> _openAnimal(Map<String, Object?> animal) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => AnimalDetailsPage(animal: animal)),
    );
    if (mounted) setState(_refresh);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Image.asset(
              'assets/green_grass.png',
              height: 112,
              width: double.infinity,
              fit: BoxFit.cover,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: const [
                        Text('খামারের প্রাণী', style: TextStyle(fontSize: 14)),
                        SizedBox(height: 6),
                        Text('তথ্য ও ওজনের ইতিহাস', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: _openAddForm,
                icon: const Icon(Icons.add),
                label: const Text('নতুন গরু'),
              ),
            ],
          ),
        ),
        Expanded(
          child: FutureBuilder<List<Map<String, Object?>>>(
            future: _animals,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return Center(child: Text('তথ্য দেখাতে সমস্যা হয়েছে: ${snapshot.error}'));
              }
              final animals = snapshot.data ?? [];
              if (animals.isEmpty) {
                return const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'এখনো কোনো গরুর তথ্য যোগ করা হয়নি।\n“নতুন গরু” বাটনে চাপ দিয়ে শুরু করুন।',
                      textAlign: TextAlign.center,
                    ),
                  ),
                );
              }
              return ListView.separated(
                padding: const EdgeInsets.all(12),
                itemCount: animals.length,
                separatorBuilder: (_, __) => const SizedBox(height: 6),
                itemBuilder: (context, index) {
                  final a = animals[index];
                  final tag = (a['tag'] ?? '').toString();
                  final name = (a['name'] ?? '').toString();
                  final currentWeight = a['currentWeight'] as num?;
                  final currentWeightText = currentWeight == null
                      ? 'ওজন যোগ করা হয়নি'
                      : 'বর্তমান ওজন: ${currentWeight.toStringAsFixed(1)} কেজি';
                  return Card(
                    child: ListTile(
                      onTap: () => _openAnimal(a),
                      leading: const CircleAvatar(child: Icon(Icons.pets)),
                      title: Text(name.isEmpty ? 'ট্যাগ: $tag' : name),
                      subtitle: Text(
                        'ট্যাগ: $tag  •  ${(a['breed'] ?? 'জাত উল্লেখ নেই')}  •  ${(a['sex'] ?? '')}\n$currentWeightText',
                      ),
                      isThreeLine: true,
                      trailing: IconButton(
                        tooltip: 'মুছুন',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () async {
                          final ok = await showDialog<bool>(
                            context: context,
                            builder: (context) => AlertDialog(
                              title: const Text('তথ্য মুছবেন?'),
                              content: const Text('এই গরুর তথ্যের সঙ্গে তার সব ওজনের ইতিহাসও মুছে যাবে।'),
                              actions: [
                                TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('না')),
                                FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('হ্যাঁ, মুছুন')),
                              ],
                            ),
                          );
                          if (ok == true) {
                            await FarmDatabase.instance.deleteAnimal(a['id'] as int);
                            if (mounted) setState(_refresh);
                          }
                        },
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}

class AddAnimalPage extends StatefulWidget {
  const AddAnimalPage({super.key});
  @override
  State<AddAnimalPage> createState() => _AddAnimalPageState();
}

class _AddAnimalPageState extends State<AddAnimalPage> {
  final _formKey = GlobalKey<FormState>();
  final _tag = TextEditingController();
  final _name = TextEditingController();
  final _breed = TextEditingController();
  final _birth = TextEditingController();
  final _initialWeight = TextEditingController();
  final _notes = TextEditingController();
  String _sex = 'মাদি';

  @override
  void dispose() {
    _tag.dispose();
    _name.dispose();
    _breed.dispose();
    _birth.dispose();
    _initialWeight.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final weightText = _initialWeight.text.trim().replaceAll(',', '.');
    final initialWeight = weightText.isEmpty ? null : double.parse(weightText);
    await FarmDatabase.instance.addAnimal(
      tag: _tag.text.trim(),
      name: _name.text.trim(),
      breed: _breed.text.trim(),
      sex: _sex,
      birthDate: _birth.text.trim(),
      notes: _notes.text.trim(),
      initialWeight: initialWeight,
    );
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('নতুন গরুর তথ্য')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text('এই সংস্করণে গরুর ছবি সংরক্ষণের কোনো ব্যবস্থা নেই।', style: TextStyle(color: Colors.green)),
            const SizedBox(height: 12),
            TextFormField(
              controller: _tag,
              decoration: const InputDecoration(labelText: 'ট্যাগ নম্বর *', border: OutlineInputBorder()),
              validator: (v) => (v == null || v.trim().isEmpty) ? 'ট্যাগ নম্বর দিন' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(controller: _name, decoration: const InputDecoration(labelText: 'গরুর নাম', border: OutlineInputBorder())),
            const SizedBox(height: 12),
            TextFormField(controller: _breed, decoration: const InputDecoration(labelText: 'জাত', border: OutlineInputBorder())),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: _sex,
              decoration: const InputDecoration(labelText: 'লিঙ্গ', border: OutlineInputBorder()),
              items: const [
                DropdownMenuItem(value: 'মাদি', child: Text('মাদি')),
                DropdownMenuItem(value: 'পুরুষ', child: Text('পুরুষ')),
              ],
              onChanged: (v) => setState(() => _sex = v ?? 'মাদি'),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _birth,
              readOnly: true,
              decoration: const InputDecoration(labelText: 'জন্মতারিখ (ঐচ্ছিক)', border: OutlineInputBorder(), suffixIcon: Icon(Icons.calendar_month)),
              onTap: () async {
                final date = await showDatePicker(
                  context: context,
                  firstDate: DateTime(1990),
                  lastDate: DateTime.now(),
                  initialDate: DateTime.now(),
                );
                if (date != null) _birth.text = DateFormat('yyyy-MM-dd').format(date);
              },
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _initialWeight,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'বর্তমান ওজন কেজিতে (ঐচ্ছিক)', border: OutlineInputBorder(), suffixText: 'কেজি'),
              validator: (v) {
                if (v == null || v.trim().isEmpty) return null;
                final value = double.tryParse(v.trim().replaceAll(',', '.'));
                if (value == null || value <= 0) return 'সঠিক ওজন লিখুন';
                return null;
              },
            ),
            const SizedBox(height: 12),
            TextFormField(controller: _notes, maxLines: 3, decoration: const InputDecoration(labelText: 'অন্যান্য তথ্য', border: OutlineInputBorder())),
            const SizedBox(height: 20),
            FilledButton.icon(onPressed: _save, icon: const Icon(Icons.save), label: const Text('সংরক্ষণ করুন')),
          ],
        ),
      ),
    );
  }
}

class AnimalDetailsPage extends StatefulWidget {
  final Map<String, Object?> animal;
  const AnimalDetailsPage({super.key, required this.animal});

  @override
  State<AnimalDetailsPage> createState() => _AnimalDetailsPageState();
}

class _AnimalDetailsPageState extends State<AnimalDetailsPage> {
  late Future<List<Map<String, Object?>>> _records;

  int get _animalId => widget.animal['id'] as int;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  void _refresh() {
    _records = FarmDatabase.instance.getWeightRecords(_animalId);
  }

  Future<void> _addWeight() async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => AddWeightPage(animalId: _animalId)),
    );
    if (saved == true && mounted) setState(_refresh);
  }

  String _dateText(String value) {
    final date = DateTime.tryParse(value);
    return date == null ? value : DateFormat('dd-MM-yyyy').format(date);
  }

  @override
  Widget build(BuildContext context) {
    final name = (widget.animal['name'] ?? '').toString();
    final tag = (widget.animal['tag'] ?? '').toString();
    return Scaffold(
      appBar: AppBar(title: Text(name.isEmpty ? 'গরু: $tag' : name)),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addWeight,
        icon: const Icon(Icons.add),
        label: const Text('ওজন যোগ করুন'),
      ),
      body: FutureBuilder<List<Map<String, Object?>>>(
        future: _records,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(child: Text('ওজনের তথ্য দেখাতে সমস্যা হয়েছে: ${snapshot.error}'));
          }
          final records = snapshot.data ?? [];
          final ascending = records.reversed.toList();
          final latestWeight = records.isEmpty ? null : (records.first['weight'] as num).toDouble();
          double? dailyGain;
          double? totalGain;
          int? daysBetween;
          if (ascending.length >= 2) {
            final first = ascending.first;
            final last = ascending.last;
            final firstDate = DateTime.tryParse((first['weightDate'] ?? '').toString());
            final lastDate = DateTime.tryParse((last['weightDate'] ?? '').toString());
            if (firstDate != null && lastDate != null) {
              daysBetween = lastDate.difference(firstDate).inDays;
              totalGain = (last['weight'] as num).toDouble() - (first['weight'] as num).toDouble();
              if (daysBetween > 0) dailyGain = totalGain / daysBetween;
            }
          }

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 90),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name.isEmpty ? 'ট্যাগ: $tag' : name, style: Theme.of(context).textTheme.titleLarge),
                      const SizedBox(height: 8),
                      Text('ট্যাগ: $tag'),
                      Text('জাত: ${(widget.animal['breed'] ?? 'উল্লেখ নেই')}'),
                      Text('লিঙ্গ: ${(widget.animal['sex'] ?? 'উল্লেখ নেই')}'),
                      if ((widget.animal['birthDate'] ?? '').toString().isNotEmpty)
                        Text('জন্মতারিখ: ${_dateText(widget.animal['birthDate'].toString())}'),
                      if ((widget.animal['notes'] ?? '').toString().isNotEmpty)
                        Text('অন্যান্য তথ্য: ${widget.animal['notes']}'),
                    ],
                  ),
                ),
              ),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('ওজনের সারসংক্ষেপ', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 10),
                      Text(
                        latestWeight == null ? 'বর্তমান ওজন: রেকর্ড নেই' : 'বর্তমান ওজন: ${latestWeight.toStringAsFixed(1)} কেজি',
                        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.green),
                      ),
                      if (records.isNotEmpty) Text('সর্বশেষ মাপার তারিখ: ${_dateText(records.first['weightDate'].toString())}'),
                      const SizedBox(height: 8),
                      if (records.length >= 2 && daysBetween != null && daysBetween! > 0) ...[
                        Text('প্রথম থেকে সর্বশেষ ওজনের পরিবর্তন: ${totalGain! >= 0 ? '+' : ''}${totalGain!.toStringAsFixed(1)} কেজি'),
                        Text('সময়: $daysBetween দিন'),
                        Text('দৈনিক গড় ওজন বৃদ্ধি: ${(dailyGain! * 1000).toStringAsFixed(0)} গ্রাম/দিন'),
                      ] else
                        const Text('দৈনিক গড় বৃদ্ধি দেখতে অন্তত দুইটি ভিন্ন তারিখের ওজন যোগ করুন।'),
                      const SizedBox(height: 4),
                      const Text('নোট: হিসাবটি প্রথম ও সর্বশেষ রেকর্ডের পার্থক্য থেকে করা হয়।'),
                    ],
                  ),
                ),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(4, 12, 4, 8),
                child: Text('ওজনের ইতিহাস', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              ),
              if (records.isEmpty)
                const Card(child: Padding(padding: EdgeInsets.all(18), child: Text('এখনো কোনো ওজনের রেকর্ড নেই। “ওজন যোগ করুন” বাটনে চাপ দিন।')))
              else
                ...records.map((record) {
                  final weight = (record['weight'] as num).toDouble();
                  final note = (record['notes'] ?? '').toString();
                  return Card(
                    child: ListTile(
                      leading: const CircleAvatar(child: Icon(Icons.monitor_weight_outlined)),
                      title: Text('${weight.toStringAsFixed(1)} কেজি'),
                      subtitle: Text('${_dateText(record['weightDate'].toString())}${note.isEmpty ? '' : '\n$note'}'),
                      isThreeLine: note.isNotEmpty,
                      trailing: IconButton(
                        tooltip: 'এই রেকর্ড মুছুন',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () async {
                          final ok = await showDialog<bool>(
                            context: context,
                            builder: (context) => AlertDialog(
                              title: const Text('ওজনের রেকর্ড মুছবেন?'),
                              content: const Text('শুধু এই ওজনের রেকর্ডটি মুছে যাবে।'),
                              actions: [
                                TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('না')),
                                FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('মুছুন')),
                              ],
                            ),
                          );
                          if (ok == true) {
                            await FarmDatabase.instance.deleteWeightRecord(record['id'] as int);
                            if (mounted) setState(_refresh);
                          }
                        },
                      ),
                    ),
                  );
                }),
            ],
          );
        },
      ),
    );
  }
}

class AddWeightPage extends StatefulWidget {
  final int animalId;
  const AddWeightPage({super.key, required this.animalId});

  @override
  State<AddWeightPage> createState() => _AddWeightPageState();
}

class _AddWeightPageState extends State<AddWeightPage> {
  final _formKey = GlobalKey<FormState>();
  final _weight = TextEditingController();
  final _notes = TextEditingController();
  DateTime _selectedDate = DateTime.now();
  bool _saving = false;

  @override
  void dispose() {
    _weight.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _chooseDate() async {
    final date = await showDatePicker(
      context: context,
      firstDate: DateTime(1990),
      lastDate: DateTime.now(),
      initialDate: _selectedDate,
    );
    if (date != null) setState(() => _selectedDate = date);
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final weight = double.parse(_weight.text.trim().replaceAll(',', '.'));
      await FarmDatabase.instance.addWeightRecord(
        animalId: widget.animalId,
        weight: weight,
        weightDate: DateFormat('yyyy-MM-dd').format(_selectedDate),
        notes: _notes.text.trim(),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('সংরক্ষণ করা যায়নি: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('নতুন ওজনের রেকর্ড')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextFormField(
              controller: _weight,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'ওজন *', hintText: 'যেমন: 145.5', suffixText: 'কেজি', border: OutlineInputBorder()),
              validator: (v) {
                final value = double.tryParse((v ?? '').trim().replaceAll(',', '.'));
                if (value == null || value <= 0) return 'সঠিক ওজন লিখুন';
                return null;
              },
            ),
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: _chooseDate,
              icon: const Icon(Icons.calendar_month),
              label: Text('ওজন মাপার তারিখ: ${DateFormat('dd-MM-yyyy').format(_selectedDate)}'),
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _notes,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'মন্তব্য (ঐচ্ছিক)', hintText: 'যেমন: সকালে খাবারের আগে ওজন', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: const Icon(Icons.save),
              label: Text(_saving ? 'সংরক্ষণ হচ্ছে...' : 'ওজন সংরক্ষণ করুন'),
            ),
          ],
        ),
      ),
    );
  }
}

class FeedManagementPage extends StatefulWidget {
  const FeedManagementPage({super.key});
  @override
  State<FeedManagementPage> createState() => _FeedManagementPageState();
}

class _FeedManagementPageState extends State<FeedManagementPage> {
  late Future<List<Map<String, Object?>>> _records;
  final _name = TextEditingController();
  final _quantity = TextEditingController();
  final _cost = TextEditingController();
  final _notes = TextEditingController();
  DateTime _date = DateTime.now();

  @override
  void initState() { super.initState(); _refresh(); }
  @override
  void dispose() { _name.dispose(); _quantity.dispose(); _cost.dispose(); _notes.dispose(); super.dispose(); }
  void _refresh() {
    _records = FarmDatabase.instance.database.then((db) => db.query('feed_records', orderBy: 'feedDate DESC, id DESC'));
  }

  Future<void> _add() async {
    _name.clear(); _quantity.clear(); _cost.clear(); _notes.clear(); _date = DateTime.now();
    final saved = await showModalBottomSheet<bool>(
      context: context, isScrollControlled: true,
      builder: (sheet) => StatefulBuilder(builder: (context, setSheet) => Padding(
        padding: EdgeInsets.fromLTRB(16, 18, 16, MediaQuery.of(context).viewInsets.bottom + 18),
        child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('খাদ্যের রেকর্ড যোগ করুন', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          TextField(controller: _name, decoration: const InputDecoration(labelText: 'খাদ্যের নাম', border: OutlineInputBorder())),
          const SizedBox(height: 10),
          TextField(controller: _quantity, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'পরিমাণ (কেজি)', border: OutlineInputBorder())),
          const SizedBox(height: 10),
          TextField(controller: _cost, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'খরচ (টাকা, ঐচ্ছিক)', border: OutlineInputBorder())),
          const SizedBox(height: 10),
          TextField(controller: _notes, maxLines: 2, decoration: const InputDecoration(labelText: 'মন্তব্য', border: OutlineInputBorder())),
          const SizedBox(height: 8),
          OutlinedButton.icon(onPressed: () async {
            final d = await showDatePicker(context: context, firstDate: DateTime(1990), lastDate: DateTime.now(), initialDate: _date);
            if (d != null) setSheet(() => _date = d);
          }, icon: const Icon(Icons.calendar_month), label: Text(DateFormat('dd-MM-yyyy').format(_date))),
          const SizedBox(height: 10),
          FilledButton(onPressed: () async {
            final q = double.tryParse(_quantity.text.trim().replaceAll(',', '.'));
            final c = _cost.text.trim().isEmpty ? 0.0 : double.tryParse(_cost.text.trim().replaceAll(',', '.'));
            if (_name.text.trim().isEmpty || q == null || q <= 0 || c == null || c < 0) {
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('খাদ্যের নাম ও সঠিক পরিমাণ দিন; খরচ শূন্য বা বেশি হতে হবে।')));
              return;
            }
            final db = await FarmDatabase.instance.database;
            await db.insert('feed_records', {'feedName': _name.text.trim(), 'quantityKg': q, 'cost': c, 'feedDate': DateFormat('yyyy-MM-dd').format(_date), 'notes': _notes.text.trim(), 'createdAt': DateTime.now().toIso8601String(),
        'updatedAt': DateTime.now().toIso8601String(),
          'syncKey': newSyncKey()});
            if (sheet.mounted) Navigator.pop(sheet, true);
          }, child: const Text('সংরক্ষণ করুন')),
        ])),
      )),
    );
    if (saved == true && mounted) setState(_refresh);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    floatingActionButton: FloatingActionButton.extended(onPressed: _add, icon: const Icon(Icons.add), label: const Text('খাদ্য যোগ করুন')),
    body: Column(children: [
      const Padding(padding: EdgeInsets.fromLTRB(16, 12, 16, 4), child: Card(child: ListTile(leading: Icon(Icons.grass, size: 34), title: Text('খাদ্য ব্যবস্থাপনা'), subtitle: Text('খাদ্যের নাম, পরিমাণ, তারিখ ও খরচ সংরক্ষণ করুন।')))),
      Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 8), child: OutlinedButton.icon(
        onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const IdealFeedPage())),
        icon: const Icon(Icons.menu_book), label: const Text('গরুর ধরন অনুযায়ী আদর্শ খাদ্য তালিকা'),
      )),
      Expanded(child: FutureBuilder<List<Map<String, Object?>>>(future: _records, builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
        if (snap.hasError) return Center(child: Text('তথ্য লোড হয়নি: ${snap.error}'));
        final rows = snap.data ?? [];
        if (rows.isEmpty) return const Center(child: Text('এখনো খাদ্যের রেকর্ড নেই।\n“খাদ্য যোগ করুন” চাপুন।', textAlign: TextAlign.center));
        final total = rows.fold<double>(0, (v, r) => v + ((r['cost'] as num?)?.toDouble() ?? 0));
        return Column(children: [
          Padding(padding: const EdgeInsets.all(12), child: Text('মোট রেকর্ড: ${rows.length}  |  মোট খরচ: ${total.toStringAsFixed(2)} টাকা')),
          Expanded(child: ListView.builder(padding: const EdgeInsets.only(bottom: 90), itemCount: rows.length, itemBuilder: (context, i) {
            final r = rows[i]; final d = DateTime.tryParse(r['feedDate'].toString());
            final date = d == null ? r['feedDate'].toString() : DateFormat('dd-MM-yyyy').format(d);
            return Card(child: ListTile(leading: const CircleAvatar(child: Icon(Icons.grass)), title: Text(r['feedName'].toString()), subtitle: Text('$date • ${(r['quantityKg'] as num).toStringAsFixed(2)} কেজি • ${((r['cost'] as num?) ?? 0).toStringAsFixed(2)} টাকা'), trailing: IconButton(icon: const Icon(Icons.delete_outline), onPressed: () async {
              final yes = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(title: const Text('রেকর্ড মুছবেন?'), actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('না')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('মুছুন'))]));
              if (yes == true) { final db = await FarmDatabase.instance.database; await db.delete('feed_records', where: 'id = ?', whereArgs: [r['id']]); if (mounted) setState(_refresh); }
            })));
          }))
        ]);
      }))
    ]),
  );
}

class FarmGuidePage extends StatelessWidget {
  const FarmGuidePage({super.key});

  Widget _section(String title, List<Widget> children, {IconData icon = Icons.info_outline}) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [Icon(icon, color: Colors.green), const SizedBox(width: 8),
            Expanded(child: Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)))]),
          const SizedBox(height: 10),
          ...children,
        ]),
      ),
    );
  }

  Widget _line(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 7),
    child: Text(text, style: const TextStyle(height: 1.35)),
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('খাদ্য চার্ট ও স্বাস্থ্য নির্দেশিকা')),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        _section('১) ১০০ কেজি দানাদার খাদ্যের নমুনা অনুপাত', [
          _line('ভাঙা ভুট্টা — ৩০ কেজি'),
          _line('গমের ভুসি — ২৫ কেজি'),
          _line('চালের কুঁড়া/রাইস পলিশ — ১৬ কেজি'),
          _line('সরিষার খল — ১২ কেজি'),
          _line('সয়াবিন মিল — ১৫ কেজি'),
          _line('মিনারেল মিক্স — ১ কেজি'),
          _line('DCP — ০.৫ কেজি'),
          _line('লবণ — ০.৫ কেজি'),
          const Divider(),
          const Text('মোট = ১০০ কেজি', style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          _line('এটি প্রাথমিক নমুনা, চূড়ান্ত ফর্মুলা নয়। কাঁচামালের পুষ্টিমান, মিনারেল মিক্সের লেবেল, গরুর ওজন, দুধ ও গর্ভাবস্থা অনুযায়ী পুষ্টিবিদ/পশুচিকিৎসকের মাধ্যমে সমন্বয় করুন।'),
        ], icon: Icons.scale),
        _section('২) গরুর ধরন অনুযায়ী খাবার', [
          _line('দুধেল গাভী: ভালো মানের সবুজ ঘাস ও শুকনা আঁশজাতীয় খাবার নিয়মিত দিন। দানাদার খাবারের পরিমাণ দুধ উৎপাদন, শরীরের ওজন ও ঘাসের মান অনুযায়ী ঠিক করুন। প্রচলিত প্রাথমিক হিসাব প্রায় প্রতি ২.৫–৩ লিটার দুধে ১ কেজি দানাদার; এটি সব গরুর জন্য একই নিয়ম নয়।'),
          _line('গর্ভবতী গাভী: শেষ ২–৩ মাসে ভ্রূণের বৃদ্ধি ও শরীরের অবস্থা বিবেচনায় সুষম খাবার দিন। হঠাৎ অতিরিক্ত দানাদার বা ক্যালসিয়াম সাপ্লিমেন্ট দেবেন না।'),
          _line('বাছুর: জন্মের পর দ্রুত শালদুধ নিশ্চিত করুন। বয়স অনুযায়ী দুধ, পরিষ্কার পানি, ভালো মানের calf starter ও নরম ঘাস ধীরে ধীরে শুরু করুন। দুধ ছাড়ানোর সময় বাছুরের খাবার গ্রহণ ও স্বাস্থ্য বিবেচনা করুন।'),
          _line('বাড়ন্ত ষাঁড়/হিফার: পর্যাপ্ত আঁশ, শক্তি ও প্রোটিন দিন; নিয়মিত ওজন মেপে খাবার সমন্বয় করুন।'),
          _line('সব গরুর জন্য: পরিষ্কার পানি সবসময়, খাবার পরিবর্তন ৭–১০ দিনে ধীরে ধীরে, ছত্রাক/পচা খাবার বর্জন করুন।'),
        ], icon: Icons.restaurant),
        _section('৩) টিকা ও প্রতিরোধমূলক স্বাস্থ্য পরিকল্পনা', [
          _line('খামারের টিকা পরিকল্পনায় সাধারণত ক্ষুরা রোগ (FMD), বাদলা (BQ), তড়কা/হেমোরেজিক সেপটিসেমিয়া (HS), লাম্পি স্কিন ডিজিজ (LSD) এবং প্রয়োজন অনুযায়ী ব্রুসেলোসিস অন্তর্ভুক্ত হতে পারে।'),
          _line('টিকার বয়স, ডোজ, পুনরায় দেওয়ার ব্যবধান ও মৌসুম স্থানীয় রোগ পরিস্থিতি, টিকার ব্র্যান্ড এবং সরকারি প্রাণিসম্পদ নির্দেশনার ওপর নির্ভর করে। তাই উপজেলা প্রাণিসম্পদ দপ্তর/রেজিস্টার্ড পশুচিকিৎসকের কাছ থেকে খামারভিত্তিক লিখিত ক্যালেন্ডার নিন।'),
          _line('টিকা দেওয়ার তারিখ, গরুর ট্যাগ, টিকার নাম, ব্যাচ নম্বর, মেয়াদ ও পরবর্তী তারিখ অ্যাপের “রেকর্ড” বিভাগে সংরক্ষণ করুন। অসুস্থ বা জ্বরযুক্ত গরুকে টিকা দেওয়ার আগে চিকিৎসকের পরামর্শ নিন।'),
        ], icon: Icons.vaccines),
        _section('৪) সাধারণ রোগের সতর্ক লক্ষণ ও করণীয়', [
          _line('জ্বর, খাবার বন্ধ, ঝিমুনি, দুধ কমে যাওয়া: তাপমাত্রা মাপুন, আলাদা পর্যবেক্ষণে রাখুন, পরিষ্কার পানি দিন এবং দ্রুত পশুচিকিৎসকের সঙ্গে যোগাযোগ করুন।'),
          _line('মুখ/পায়ে ফোসকা বা অতিরিক্ত লালা: ক্ষুরা রোগের সন্দেহ হতে পারে। গরু চলাচল বন্ধ, আলাদা রাখুন এবং দ্রুত প্রাণিসম্পদ দপ্তরকে জানান।'),
          _line('চামড়ায় গুটি/ফোলা, জ্বর: LSD-সহ বিভিন্ন রোগের লক্ষণ হতে পারে। আলাদা রাখুন, পোকামাকড় নিয়ন্ত্রণ করুন এবং চিকিৎসক ডাকুন।'),
          _line('পেট ফুলে যাওয়া, শ্বাসকষ্ট, পড়ে থাকা, খিঁচুনি, রক্তপাত বা প্রসবের জটিলতা: জরুরি অবস্থা—অবিলম্বে পশুচিকিৎসক ডাকুন।'),
          _line('নিজে থেকে অ্যান্টিবায়োটিক, স্টেরয়েড, ব্যথানাশক বা ইনজেকশনের ডোজ নির্ধারণ করবেন না। রোগ নির্ণয় ও ওজন অনুযায়ী চিকিৎসক ওষুধ দেবেন।'),
        ], icon: Icons.health_and_safety),
        _section('৫) দৈনিক ব্যবস্থাপনার চেকলিস্ট', [
          _line('প্রতিদিন: খাবার-পানি গ্রহণ, জাবর কাটা, গোবর, চলাফেরা ও দুধের পরিবর্তন লক্ষ্য করুন।'),
          _line('নিয়মিত: ওজন, শরীরের অবস্থা, খুর, কৃমিনাশক পরিকল্পনা, টিকা ও প্রজননের তারিখ রেকর্ড করুন।'),
          _line('নতুন গরু আনলে: আলাদা রেখে পর্যবেক্ষণ ও স্বাস্থ্য পরীক্ষা করান।'),
        ], icon: Icons.fact_check),
        const Card(child: Padding(
          padding: EdgeInsets.all(14),
          child: Text('গুরুত্বপূর্ণ: এই নির্দেশিকা সাধারণ ব্যবস্থাপনার সহায়িকা। খাদ্যের চূড়ান্ত রেশন, টিকা ও রোগের চিকিৎসা গরুর বয়স, ওজন, গর্ভাবস্থা, স্থানীয় রোগ পরিস্থিতি এবং পশুচিকিৎসকের পরীক্ষার ভিত্তিতে নির্ধারণ করতে হবে।',
            style: TextStyle(fontWeight: FontWeight.w600)),
        )),
      ]),
    );
  }
}

class MilkManagementPage extends StatefulWidget {
  const MilkManagementPage({super.key});
  @override
  State<MilkManagementPage> createState() => _MilkManagementPageState();
}

class _MilkManagementPageState extends State<MilkManagementPage> {
  Future<List<Map<String, Object?>>> _records = Future.value([]);
  List<Map<String, Object?>> _animals = [];
  int? _selectedAnimalId;
  final _morning = TextEditingController();
  final _evening = TextEditingController();
  final _notes = TextEditingController();
  DateTime _date = DateTime.now();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _morning.dispose();
    _evening.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final db = await FarmDatabase.instance.database;
    _animals = await FarmDatabase.instance.getAnimals();
    _records = db.rawQuery('''
      SELECT milk_records.*, animals.tag, animals.name
      FROM milk_records LEFT JOIN animals ON animals.id = milk_records.animalId
      ORDER BY milk_records.milkDate DESC, milk_records.id DESC
    ''');
    if (mounted) setState(() {});
  }

  Future<void> _addRecord() async {
    if (_animals.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('আগে গরুর বিভাগ থেকে অন্তত একটি গরু যোগ করুন।')));
      return;
    }
    _selectedAnimalId = _animals.first['id'] as int;
    _morning.clear(); _evening.clear(); _notes.clear(); _date = DateTime.now();
    final saved = await showModalBottomSheet<bool>(
      context: context, isScrollControlled: true,
      builder: (sheet) => StatefulBuilder(builder: (context, setSheet) => Padding(
        padding: EdgeInsets.fromLTRB(16, 18, 16, MediaQuery.of(context).viewInsets.bottom + 18),
        child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('দুধের দৈনিক রেকর্ড', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
            value: _selectedAnimalId,
            decoration: const InputDecoration(labelText: 'গরু নির্বাচন করুন', border: OutlineInputBorder()),
            items: _animals.map((a) => DropdownMenuItem<int>(value: a['id'] as int, child: Text('${a['tag']} ${(a['name'] ?? '').toString()}'))).toList(),
            onChanged: (v) => setSheet(() => _selectedAnimalId = v),
          ),
          const SizedBox(height: 10),
          TextField(controller: _morning, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'সকালের দুধ (লিটার)', border: OutlineInputBorder())),
          const SizedBox(height: 10),
          TextField(controller: _evening, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'বিকালের দুধ (লিটার)', border: OutlineInputBorder())),
          const SizedBox(height: 10),
          TextField(controller: _notes, maxLines: 2, decoration: const InputDecoration(labelText: 'মন্তব্য (ঐচ্ছিক)', border: OutlineInputBorder())),
          const SizedBox(height: 8),
          OutlinedButton.icon(onPressed: () async {
            final d = await showDatePicker(context: context, firstDate: DateTime(1990), lastDate: DateTime.now(), initialDate: _date);
            if (d != null) setSheet(() => _date = d);
          }, icon: const Icon(Icons.calendar_month), label: Text(DateFormat('dd-MM-yyyy').format(_date))),
          const SizedBox(height: 10),
          FilledButton(onPressed: () async {
            final m = _morning.text.trim().isEmpty ? 0.0 : double.tryParse(_morning.text.trim().replaceAll(',', '.'));
            final e = _evening.text.trim().isEmpty ? 0.0 : double.tryParse(_evening.text.trim().replaceAll(',', '.'));
            if (_selectedAnimalId == null || m == null || e == null || m < 0 || e < 0 || m + e <= 0) {
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('সকালের/বিকালের দুধের সঠিক পরিমাণ লিখুন। মোট দুধ শূন্যের বেশি হতে হবে।')));
              return;
            }
            final db = await FarmDatabase.instance.database;
            await db.insert('milk_records', {'animalId': _selectedAnimalId, 'milkDate': DateFormat('yyyy-MM-dd').format(_date), 'morningLiters': m, 'eveningLiters': e, 'notes': _notes.text.trim(), 'createdAt': DateTime.now().toIso8601String(),
        'updatedAt': DateTime.now().toIso8601String(),
          'syncKey': newSyncKey()});
            if (sheet.mounted) Navigator.pop(sheet, true);
          }, child: const Text('সংরক্ষণ করুন')),
        ])),
      )),
    );
    if (saved == true && mounted) setState(() { _load(); });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    floatingActionButton: FloatingActionButton.extended(onPressed: _addRecord, icon: const Icon(Icons.add), label: const Text('দুধের হিসাব যোগ করুন')),
    body: Column(children: [
      const Padding(padding: EdgeInsets.all(16), child: Card(child: ListTile(leading: Icon(Icons.water_drop, size: 34), title: Text('দৈনিক দুধ উৎপাদন'), subtitle: Text('গরুভিত্তিক সকাল ও বিকালের দুধের হিসাব রাখুন।')))),
      Expanded(child: FutureBuilder<List<Map<String, Object?>>>(future: _records, builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
        if (snap.hasError) return Center(child: Text('তথ্য লোড হয়নি: ${snap.error}'));
        final rows = snap.data ?? [];
        if (rows.isEmpty) return const Center(child: Text('এখনো দুধের কোনো হিসাব নেই।\n“দুধের হিসাব যোগ করুন” চাপুন।', textAlign: TextAlign.center));
        final total = rows.fold<double>(0, (v, r) => v + (r['morningLiters'] as num).toDouble() + (r['eveningLiters'] as num).toDouble());
        return Column(children: [
          Padding(padding: const EdgeInsets.all(12), child: Text('মোট রেকর্ড: ${rows.length}  |  মোট দুধ: ${total.toStringAsFixed(2)} লিটার', style: const TextStyle(fontWeight: FontWeight.bold))),
          Expanded(child: ListView.builder(padding: const EdgeInsets.only(bottom: 90), itemCount: rows.length, itemBuilder: (context, i) {
            final r = rows[i]; final d = DateTime.tryParse(r['milkDate'].toString());
            final date = d == null ? r['milkDate'].toString() : DateFormat('dd-MM-yyyy').format(d);
            final name = '${r['tag'] ?? 'গরু'} ${(r['name'] ?? '').toString()}'.trim();
            final dayTotal = (r['morningLiters'] as num).toDouble() + (r['eveningLiters'] as num).toDouble();
            return Card(child: ListTile(
              leading: const CircleAvatar(child: Icon(Icons.water_drop)),
              title: Text(name),
              subtitle: Text('$date  •  সকাল: ${r['morningLiters']} L  •  বিকাল: ${r['eveningLiters']} L\nমোট: ${dayTotal.toStringAsFixed(2)} লিটার'),
              isThreeLine: true,
              trailing: IconButton(icon: const Icon(Icons.delete_outline), onPressed: () async {
                final yes = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(title: const Text('রেকর্ড মুছবেন?'), actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('না')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('মুছুন'))]));
                if (yes == true) { final db = await FarmDatabase.instance.database; await db.delete('milk_records', where: 'id = ?', whereArgs: [r['id']]); if (mounted) setState(() { _load(); }); }
              }),
            ));
          }))
        ]);
      }))
    ]),
  );
}

class HealthManagementPage extends StatefulWidget {
  const HealthManagementPage({super.key});
  @override
  State<HealthManagementPage> createState() => _HealthManagementPageState();
}
class _HealthManagementPageState extends State<HealthManagementPage> {
  Future<List<Map<String, Object?>>> _records = Future.value([]);
  List<Map<String, Object?>> _animals = [];
  int? _animalId;
  String _type = 'চিকিৎসা';
  final _title = TextEditingController();
  final _details = TextEditingController();
  final _cost = TextEditingController();
  final _dosage = TextEditingController();
  final _duration = TextEditingController();
  final _vetName = TextEditingController();
  DateTime _date = DateTime.now();
  DateTime? _nextDate;
  static const _types = ['চিকিৎসা', 'টিকা', 'কৃমিনাশক', 'হিট/প্রজনন', 'গর্ভধারণ পরীক্ষা', 'প্রসব'];

  @override
  void initState() { super.initState(); _load(); }
  @override
  void dispose() { _title.dispose(); _details.dispose(); _cost.dispose(); _dosage.dispose(); _duration.dispose(); _vetName.dispose(); super.dispose(); }
  Future<void> _load() async {
    final db = await FarmDatabase.instance.database;
    _animals = await FarmDatabase.instance.getAnimals();
    _records = db.rawQuery('SELECT health_records.*, animals.tag, animals.name FROM health_records LEFT JOIN animals ON animals.id = health_records.animalId ORDER BY health_records.recordDate DESC, health_records.id DESC');
    if (mounted) setState(() {});
  }
  String _fmt(Object? value) {
    final d = DateTime.tryParse((value ?? '').toString());
    return d == null ? (value ?? '').toString() : DateFormat('dd-MM-yyyy').format(d);
  }
  Future<void> _add() async {
    if (_animals.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('আগে গরুর বিভাগে একটি গরু যোগ করুন।')));
      return;
    }
    _animalId = _animals.first['id'] as int;
    _type = _types.first; _title.clear(); _details.clear(); _cost.clear(); _dosage.clear(); _duration.clear(); _vetName.clear();
    _date = DateTime.now(); _nextDate = null;
    final saved = await showModalBottomSheet<bool>(
      context: context, isScrollControlled: true,
      builder: (sheet) => StatefulBuilder(builder: (context, setSheet) => Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(context).viewInsets.bottom + 16),
        child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('চিকিৎসা ও প্রজননের রেকর্ড', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 10),
          DropdownButtonFormField<int>(
            value: _animalId, decoration: const InputDecoration(labelText: 'গরু নির্বাচন', border: OutlineInputBorder()),
            items: _animals.map((a) => DropdownMenuItem<int>(value: a['id'] as int, child: Text('${a['tag']} ${a['name'] ?? ''}'))).toList(),
            onChanged: (v) => setSheet(() => _animalId = v)),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            value: _type, decoration: const InputDecoration(labelText: 'রেকর্ডের ধরন', border: OutlineInputBorder()),
            items: _types.map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
            onChanged: (v) { if (v != null) setSheet(() => _type = v); }),
          const SizedBox(height: 10),
          TextField(controller: _title, decoration: const InputDecoration(labelText: 'ওষুধ/টিকা/ঘটনার নাম', border: OutlineInputBorder())),
          const SizedBox(height: 10),
          TextField(controller: _dosage, decoration: const InputDecoration(labelText: 'ওষুধের মাত্রা (পশুচিকিৎসকের নির্দেশ অনুযায়ী)', border: OutlineInputBorder())),
          const SizedBox(height: 10),
          TextField(controller: _duration, decoration: const InputDecoration(labelText: 'কত দিন/কতবার (ঐচ্ছিক)', border: OutlineInputBorder())),
          const SizedBox(height: 10),
          TextField(controller: _vetName, decoration: const InputDecoration(labelText: 'পশুচিকিৎসকের নাম/যোগাযোগ (ঐচ্ছিক)', border: OutlineInputBorder())),
          const SizedBox(height: 10),
          TextField(controller: _details, maxLines: 2, decoration: const InputDecoration(labelText: 'রোগের লক্ষণ/পরামর্শ/অন্যান্য বিবরণ', border: OutlineInputBorder())),
          const SizedBox(height: 10),
          TextField(controller: _cost, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'খরচ (টাকা, ঐচ্ছিক)', border: OutlineInputBorder())),
          OutlinedButton(onPressed: () async {
            final d = await showDatePicker(context: context, firstDate: DateTime(1990), lastDate: DateTime.now(), initialDate: _date);
            if (d != null) setSheet(() => _date = d);
          }, child: Text('তারিখ: ${DateFormat('dd-MM-yyyy').format(_date)}')),
          OutlinedButton(onPressed: () async {
            final d = await showDatePicker(context: context, firstDate: DateTime.now(), lastDate: DateTime(2100), initialDate: _nextDate ?? DateTime.now());
            if (d != null) setSheet(() => _nextDate = d);
          }, child: Text(_nextDate == null ? 'পরবর্তী তারিখ (ঐচ্ছিক)' : 'পরবর্তী: ${DateFormat('dd-MM-yyyy').format(_nextDate!)}')),
          if (_nextDate != null) TextButton(onPressed: () => setSheet(() => _nextDate = null), child: const Text('পরবর্তী তারিখ বাদ দিন')),
          FilledButton(onPressed: () async {
            final cost = _cost.text.trim().isEmpty ? 0.0 : double.tryParse(_cost.text.trim().replaceAll(',', '.'));
            if (_animalId == null || _title.text.trim().isEmpty || cost == null || cost < 0) {
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('গরু, নাম ও সঠিক খরচ লিখুন।'))); return;
            }
            final db = await FarmDatabase.instance.database;
            await db.insert('health_records', {
              'animalId': _animalId, 'recordType': _type,
              'recordDate': DateFormat('yyyy-MM-dd').format(_date),
              'nextDate': _nextDate == null ? null : DateFormat('yyyy-MM-dd').format(_nextDate!),
              'title': _title.text.trim(), 'details': _details.text.trim(),
              'dosage': _dosage.text.trim(), 'duration': _duration.text.trim(),
              'vetName': _vetName.text.trim(),
              'cost': cost, 'createdAt': DateTime.now().toIso8601String(),
        'updatedAt': DateTime.now().toIso8601String(),
          'syncKey': newSyncKey()
            });
            if (sheet.mounted) Navigator.pop(sheet, true);
          }, child: const Text('সংরক্ষণ করুন'))
        ])),
      )),
    );
    if (saved == true && mounted) setState(() { _load(); });
  }
  @override
  Widget build(BuildContext context) => Scaffold(
    floatingActionButton: FloatingActionButton.extended(onPressed: _add, icon: const Icon(Icons.add), label: const Text('রেকর্ড যোগ করুন')),
    body: Column(children: [
      const Padding(padding: EdgeInsets.all(16), child: Card(child: ListTile(leading: Icon(Icons.medical_services, size: 32), title: Text('চিকিৎসা ও প্রজনন'), subtitle: Text('চিকিৎসা, টিকা, কৃমিনাশক, হিট ও গর্ভধারণের রেকর্ড')))),
      Expanded(child: FutureBuilder<List<Map<String, Object?>>>(future: _records, builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
        if (snap.hasError) return Center(child: Text('তথ্য লোড হয়নি: ${snap.error}'));
        final rows = snap.data ?? [];
        if (rows.isEmpty) return const Center(child: Text('এখনো কোনো রেকর্ড নেই।\nরেকর্ড যোগ করুন চাপুন।', textAlign: TextAlign.center));
        return ListView.builder(padding: const EdgeInsets.only(bottom: 90), itemCount: rows.length, itemBuilder: (context, i) {
          final r = rows[i];
          final animal = '${r['tag'] ?? 'গরু'} ${r['name'] ?? ''}';
          final next = r['nextDate'] == null ? '' : ' • পরবর্তী: ${_fmt(r['nextDate'])}';
          final details = (r['details'] ?? '').toString();
          final dosage = (r['dosage'] ?? '').toString();
          final duration = (r['duration'] ?? '').toString();
          final vetName = (r['vetName'] ?? '').toString();
          return Card(child: ListTile(
            leading: const CircleAvatar(child: Icon(Icons.medical_services)),
            title: Text('${r['recordType']}: ${r['title']}'),
            subtitle: Text('$animal • ${_fmt(r['recordDate'])}$next\nখরচ: ${((r['cost'] as num?) ?? 0).toStringAsFixed(2)} টাকা'
              '${dosage.isEmpty ? '' : '\\nমাত্রা: $dosage'}'
              '${duration.isEmpty ? '' : '\\nসময়কাল: $duration'}'
              '${vetName.isEmpty ? '' : '\\nচিকিৎসক: $vetName'}'
              '${details.isEmpty ? '' : '\\nবিবরণ: $details'}'),
            isThreeLine: true,
            trailing: IconButton(icon: const Icon(Icons.delete_outline), onPressed: () async {
              final yes = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(title: const Text('রেকর্ড মুছবেন?'), actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('না')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('মুছুন'))]));
              if (yes == true) { final db = await FarmDatabase.instance.database; await db.delete('health_records', where: 'id = ?', whereArgs: [r['id']]); if (mounted) setState(() { _load(); }); }
            })
          ));
        });
      }))
    ])
  );
}

class FinanceManagementPage extends StatefulWidget {
  const FinanceManagementPage({super.key});
  @override
  State<FinanceManagementPage> createState() => _FinanceManagementPageState();
}
class _FinanceManagementPageState extends State<FinanceManagementPage> {
  late Future<List<Map<String, Object?>>> _records;
  String _type = 'ব্যয়';
  String _category = 'খাদ্য';
  final _amount = TextEditingController();
  final _description = TextEditingController();
  DateTime _date = DateTime.now();
  static const _incomeCategories = ['দুধ বিক্রি', 'গরু বিক্রি', 'অন্যান্য আয়'];
  static const _expenseCategories = ['খাদ্য', 'চিকিৎসা', 'শ্রমিক', 'বিদ্যুৎ/পানি', 'পরিবহন', 'অন্যান্য ব্যয়'];

  @override
  void initState() { super.initState(); _refresh(); }
  @override
  void dispose() { _amount.dispose(); _description.dispose(); super.dispose(); }
  void _refresh() {
    _records = FarmDatabase.instance.database.then((db) => db.query('finance_records', orderBy: 'entryDate DESC, id DESC'));
  }
  String _fmt(Object? raw) {
    final d = DateTime.tryParse((raw ?? '').toString());
    return d == null ? (raw ?? '').toString() : DateFormat('dd-MM-yyyy').format(d);
  }
  Future<void> _add() async {
    _type = 'ব্যয়'; _category = _expenseCategories.first;
    _amount.clear(); _description.clear(); _date = DateTime.now();
    final saved = await showModalBottomSheet<bool>(
      context: context, isScrollControlled: true,
      builder: (sheet) => StatefulBuilder(builder: (context, setSheet) {
        final categories = _type == 'আয়' ? _incomeCategories : _expenseCategories;
        return Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(context).viewInsets.bottom + 16),
          child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('আয় বা ব্যয়ের হিসাব যোগ করুন', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: _type, decoration: const InputDecoration(labelText: 'হিসাবের ধরন', border: OutlineInputBorder()),
              items: const [DropdownMenuItem(value: 'আয়', child: Text('আয়')), DropdownMenuItem(value: 'ব্যয়', child: Text('ব্যয়'))],
              onChanged: (v) { if (v != null) setSheet(() { _type = v; _category = v == 'আয়' ? _incomeCategories.first : _expenseCategories.first; }); }),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              value: _category, decoration: const InputDecoration(labelText: 'খাত', border: OutlineInputBorder()),
              items: categories.map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
              onChanged: (v) { if (v != null) setSheet(() => _category = v); }),
            const SizedBox(height: 10),
            TextField(controller: _amount, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'টাকার পরিমাণ', border: OutlineInputBorder())),
            const SizedBox(height: 10),
            TextField(controller: _description, maxLines: 2, decoration: const InputDecoration(labelText: 'বিবরণ (ঐচ্ছিক)', border: OutlineInputBorder())),
            OutlinedButton.icon(onPressed: () async {
              final d = await showDatePicker(context: context, firstDate: DateTime(1990), lastDate: DateTime.now(), initialDate: _date);
              if (d != null) setSheet(() => _date = d);
            }, icon: const Icon(Icons.calendar_month), label: Text('তারিখ: ${DateFormat('dd-MM-yyyy').format(_date)}')),
            const SizedBox(height: 10),
            FilledButton(onPressed: () async {
              final amount = double.tryParse(_amount.text.trim().replaceAll(',', '.'));
              if (amount == null || amount <= 0) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('সঠিক টাকার পরিমাণ লিখুন।'))); return;
              }
              final db = await FarmDatabase.instance.database;
              await db.insert('finance_records', {
                'entryType': _type, 'category': _category, 'amount': amount,
                'entryDate': DateFormat('yyyy-MM-dd').format(_date),
                'description': _description.text.trim(), 'createdAt': DateTime.now().toIso8601String(),
        'updatedAt': DateTime.now().toIso8601String(),
          'syncKey': newSyncKey()
              });
              if (sheet.mounted) Navigator.pop(sheet, true);
            }, child: const Text('সংরক্ষণ করুন'))
          ])),
        );
      }),
    );
    if (saved == true && mounted) setState(_refresh);
  }
  @override
  Widget build(BuildContext context) => Scaffold(
    floatingActionButton: FloatingActionButton.extended(onPressed: _add, icon: const Icon(Icons.add), label: const Text('হিসাব যোগ করুন')),
    body: FutureBuilder<List<Map<String, Object?>>>(future: _records, builder: (context, snap) {
      if (snap.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
      if (snap.hasError) return Center(child: Text('হিসাব লোড হয়নি: ${snap.error}'));
      final rows = snap.data ?? [];
      final income = rows.where((r) => r['entryType'] == 'আয়').fold<double>(0, (v, r) => v + (r['amount'] as num).toDouble());
      final expense = rows.where((r) => r['entryType'] == 'ব্যয়').fold<double>(0, (v, r) => v + (r['amount'] as num).toDouble());
      return Column(children: [
        Padding(padding: const EdgeInsets.all(12), child: Column(children: [
          const ListTile(leading: Icon(Icons.account_balance_wallet, size: 32), title: Text('খামারের আয়-ব্যয়', style: TextStyle(fontWeight: FontWeight.bold)), subtitle: Text('আয়, খরচ ও বর্তমান হিসাবের সারাংশ')),
          Row(children: [
            Expanded(child: Card(child: Padding(padding: const EdgeInsets.all(10), child: Column(children: [const Text('মোট আয়'), Text('${income.toStringAsFixed(2)} ৳', style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.green))])))),
            Expanded(child: Card(child: Padding(padding: const EdgeInsets.all(10), child: Column(children: [const Text('মোট ব্যয়'), Text('${expense.toStringAsFixed(2)} ৳', style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.red))])))),
            Expanded(child: Card(child: Padding(padding: const EdgeInsets.all(10), child: Column(children: [const Text('নিট'), Text('${(income-expense).toStringAsFixed(2)} ৳', style: const TextStyle(fontWeight: FontWeight.bold))])))),
          ]),
        ])),
        Expanded(child: rows.isEmpty ? const Center(child: Text('এখনো কোনো আয়-ব্যয়ের হিসাব নেই।\nহিসাব যোগ করুন চাপুন।', textAlign: TextAlign.center)) : ListView.builder(
          padding: const EdgeInsets.only(bottom: 90), itemCount: rows.length,
          itemBuilder: (context, i) {
            final r = rows[i]; final isIncome = r['entryType'] == 'আয়';
            final desc = (r['description'] ?? '').toString();
            return Card(child: ListTile(
              leading: CircleAvatar(child: Icon(isIncome ? Icons.arrow_downward : Icons.arrow_upward)),
              title: Text('${r['category']}'),
              subtitle: Text('${_fmt(r['entryDate'])}${desc.isEmpty ? '' : '\\n$desc'}'),
              isThreeLine: desc.isNotEmpty,
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                Text('${isIncome ? '+' : '-'}${(r['amount'] as num).toStringAsFixed(2)} ৳', style: TextStyle(fontWeight: FontWeight.bold, color: isIncome ? Colors.green : Colors.red)),
                IconButton(icon: const Icon(Icons.delete_outline), onPressed: () async {
                  final yes = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(title: const Text('হিসাব মুছবেন?'), actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('না')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('মুছুন'))]));
                  if (yes == true) { final db = await FarmDatabase.instance.database; await db.delete('finance_records', where: 'id = ?', whereArgs: [r['id']]); if (mounted) setState(_refresh); }
                })
              ]),
            ));
          })),
      ]);
    }),
  );
}

class PlaceholderPage extends StatelessWidget {
  final String title;
  final String detail;
  const PlaceholderPage({super.key, required this.title, required this.detail});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.construction, size: 48),
            const SizedBox(height: 12),
            Text(title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(detail, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}


class FarmAiPage extends StatefulWidget {
  const FarmAiPage({super.key});
  @override
  State<FarmAiPage> createState() => _FarmAiPageState();
}

class _FarmAiPageState extends State<FarmAiPage> {
  StreamSubscription<List<ConnectivityResult>>? _connectivitySubscription;
  bool _autoSending = false;

  @override
  void initState() {
    super.initState();
    _connectivitySubscription = Connectivity().onConnectivityChanged.listen((results) {
      final online = results.any((result) => result != ConnectivityResult.none);
      if (online && mounted && _url.text.trim().isNotEmpty &&
          _token.text.trim().isNotEmpty && !_autoSending && !_busy) {
        _autoSending = true;
        _sendQueuedRequests().whenComplete(() => _autoSending = false);
      }
    });
  }

  final _url = TextEditingController(text: 'https://nm-farm-ai-backend.onrender.com');
  final _token = TextEditingController();
  final _question = TextEditingController();
  bool _busy = false;
  String _result = 'AI বিশ্লেষণের জন্য সার্ভারের HTTPS ঠিকানা ও অ্যাক্সেস টোকেন দিন।';
  @override
  void dispose() {
    _connectivitySubscription?.cancel();
    _url.dispose();
    _token.dispose();
    _question.dispose();
    super.dispose();
  }

  Future<Map<String, dynamic>> _postAiPayload(Map<String, dynamic> payload) async {
    final base = _url.text.trim().replaceFirst(RegExp(r'/$'), '');
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final request = await client.postUrl(Uri.parse(base + '/api/farm-analysis'));
      request.headers.contentType = ContentType.json;
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer ' + _token.text.trim());
      request.write(jsonEncode(payload));
      final response = await request.close().timeout(const Duration(seconds: 60));
      final body = await response.transform(utf8.decoder).join();
      final decoded = jsonDecode(body) as Map<String, dynamic>;
      if (response.statusCode != 200) throw Exception(decoded['error'] ?? 'সার্ভার ত্রুটি');
      return decoded;
    } finally {
      client.close(force: true);
    }
  }

  Future<void> _analyze(String reportType) async {
    if (_busy) return;
    if (_url.text.trim().isEmpty || _token.text.trim().isEmpty) {
      setState(() => _result = 'আগে AI সার্ভারের HTTPS URL এবং Access Token দিন।');
      return;
    }
    if (reportType == 'question' && _question.text.trim().length < 2) {
      setState(() => _result = 'আপনার প্রশ্ন লিখুন।');
      return;
    }
    setState(() { _busy = true; _result = 'খামারের তথ্য বিশ্লেষণ করা হচ্ছে...'; });
    try {
      final payload = <String, dynamic>{
        'reportType': reportType,
        'farmSummary': await FarmDatabase.instance.exportForSync(),
        'question': _question.text.trim(),
      };
      final decoded = await _postAiPayload(payload);
      if (!mounted) return;
      setState(() => _result = (decoded['analysis'] ?? 'বিশ্লেষণ পাওয়া যায়নি।').toString());
    } catch (e) {
      if (e.toString().contains('payload')) {
        if (mounted) setState(() => _result = 'খামারের তথ্য প্রস্তুত করা যায়নি: $e');
      } else {
        // The payload is rebuilt only when data collection succeeds.
        try {
          final payload = <String, dynamic>{
            'reportType': reportType,
            'farmSummary': await FarmDatabase.instance.exportForSync(),
            'question': _question.text.trim(),
          };
          await FarmDatabase.instance.queueAiRequest(payload, e.toString());
          if (mounted) setState(() => _result = 'সংযোগ পাওয়া যায়নি। অনুরোধটি ফোনে সংরক্ষণ করা হয়েছে। পরে “জমা অনুরোধ পাঠান” চাপুন.\nকারণ: $e');
        } catch (queueError) {
          if (mounted) setState(() => _result = 'অনুরোধ সংরক্ষণ করা যায়নি: $queueError');
        }
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sendQueuedRequests() async {
    if (_busy) return;
    if (_url.text.trim().isEmpty || _token.text.trim().isEmpty) {
      setState(() => _result = 'আগে AI সার্ভারের HTTPS URL এবং Access Token দিন।');
      return;
    }
    setState(() { _busy = true; _result = 'জমা অনুরোধগুলো পাঠানো হচ্ছে...'; });
    var sent = 0;
    var failed = 0;
    try {
      final pending = await FarmDatabase.instance.getPendingAiRequests();
      for (final item in pending) {
        final id = item['id'] as int;
        try {
          final payload = jsonDecode(item['payload'].toString()) as Map<String, dynamic>;
          final decoded = await _postAiPayload(payload);
          await FarmDatabase.instance.deletePendingAiRequest(id);
          sent++;
          if (mounted) setState(() => _result = (decoded['analysis'] ?? 'বিশ্লেষণ পাওয়া যায়নি।').toString());
        } catch (e) {
          await FarmDatabase.instance.updatePendingAiError(id, e.toString());
          failed++;
        }
      }
      final remaining = await FarmDatabase.instance.getPendingAiRequests();
      if (mounted) setState(() => _result = 'পাঠানো হয়েছে: ' + sent.toString() +
          'টি। বাকি: ' + remaining.length.toString() + 'টি। ব্যর্থ: ' + failed.toString() + 'টি।');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showQueue() async {
    final items = await FarmDatabase.instance.getPendingAiRequests();
    if (!mounted) return;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('অফলাইন Queue: ' + items.length.toString() + 'টি'),
        content: SizedBox(width: double.maxFinite, child: items.isEmpty
          ? const Text('কোনো অনুরোধ জমা নেই।')
          : ListView(shrinkWrap: true, children: items.map((item) =>
              ListTile(title: Text('অনুরোধ • ' + item['createdAt'].toString()),
                subtitle: Text((item['lastError'] ?? 'পাঠানোর অপেক্ষায়').toString()),
                trailing: IconButton(icon: const Icon(Icons.delete_outline),
                  onPressed: () async {
                    await FarmDatabase.instance.deletePendingAiRequest(item['id'] as int);
                    if (ctx.mounted) Navigator.pop(ctx);
                    if (mounted) _showQueue();
                  }))).toList())),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('বন্ধ করুন'))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('ChatGPT খামার বিশ্লেষণ')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('সার্ভার সেটিংস', style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          TextField(controller: _url, keyboardType: TextInputType.url,
            decoration: const InputDecoration(labelText: 'AI Server HTTPS URL',
              hintText: 'https://your-server.example.com', border: OutlineInputBorder())),
          const SizedBox(height: 8),
          TextField(controller: _token, obscureText: true,
            decoration: const InputDecoration(labelText: 'App Access Token', border: OutlineInputBorder())),
          const SizedBox(height: 16),
          const Text('বিশ্লেষণ', style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          TextField(controller: _question, maxLines: 3,
            decoration: const InputDecoration(labelText: 'ChatGPT-কে প্রশ্ন করুন',
              border: OutlineInputBorder())),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.icon(onPressed: _busy ? null : () => _analyze('daily'),
              icon: const Icon(Icons.today), label: const Text('দৈনিক রিপোর্ট')),
            FilledButton.icon(onPressed: _busy ? null : () => _analyze('weekly'),
              icon: const Icon(Icons.date_range), label: const Text('সাপ্তাহিক বিশ্লেষণ')),
            OutlinedButton.icon(onPressed: _busy ? null : () => _analyze('alert'),
              icon: const Icon(Icons.notifications_active), label: const Text('সমস্যা/সতর্কতা')),
            OutlinedButton.icon(onPressed: _busy ? null : () => _analyze('question'),
              icon: const Icon(Icons.question_answer), label: const Text('প্রশ্ন পাঠান')),
          ]),
          const SizedBox(height: 12),
          Wrap(spacing: 8, children: [
            OutlinedButton.icon(onPressed: _busy ? null : _sendQueuedRequests,
              icon: const Icon(Icons.cloud_upload), label: const Text('জমা অনুরোধ পাঠান')),
            TextButton.icon(onPressed: _busy ? null : _showQueue,
              icon: const Icon(Icons.inbox), label: const Text('Queue দেখুন')),
          ]),
          const SizedBox(height: 16),
          if (_busy) const LinearProgressIndicator(),
          Card(child: Padding(padding: const EdgeInsets.all(14),
            child: SelectableText(_result))),
          const SizedBox(height: 8),
          const Text('নোট: AI বিশ্লেষণের জন্য ইন্টারনেট ও চালু HTTPS সার্ভার প্রয়োজন। স্বাস্থ্যসংক্রান্ত AI পরামর্শ পশুচিকিৎসকের বিকল্প নয়।',
            style: TextStyle(fontSize: 12, color: Colors.grey)),
        ],
      ),
    );
  }
}
