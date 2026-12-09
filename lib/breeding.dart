import 'package:flutter/material.dart';
import 'main.dart';

class BreedingManagementPage extends StatefulWidget {
  const BreedingManagementPage({super.key});
  @override
  State<BreedingManagementPage> createState() => _BreedingManagementPageState();
}

class _BreedingManagementPageState extends State<BreedingManagementPage> {
  List<Map<String, Object?>> animals = [];
  List<Map<String, Object?>> records = [];
  int? animalId;
  String eventType = 'Heat';
  String result = 'অপেক্ষমাণ';
  DateTime eventDate = DateTime.now();
  DateTime? expectedCalvingDate;
  final details = TextEditingController();
  final semenCode = TextEditingController();
  bool loading = true;

  String dateText(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

  @override
  void initState() { super.initState(); _load(); }
  @override
  void dispose() { details.dispose(); semenCode.dispose(); super.dispose(); }

  Future<void> _load() async {
    final db = await FarmDatabase.instance.database;
    final animalRows = await db.query('animals', orderBy: 'tag ASC');
    final recordRows = await db.rawQuery(
      'SELECT breeding_records.*, animals.tag, animals.name FROM breeding_records LEFT JOIN animals ON animals.id = breeding_records.animalId ORDER BY breeding_records.eventDate DESC, breeding_records.id DESC',
    );
    if (!mounted) return;
    setState(() {
      animals = animalRows;
      records = recordRows;
      animalId ??= animalRows.isEmpty ? null : animalRows.first['id'] as int;
      loading = false;
    });
  }

  Future<void> _pickDate({required bool expected}) async {
    final initial = expected ? (expectedCalvingDate ?? eventDate.add(const Duration(days: 283))) : eventDate;
    final picked = await showDatePicker(context: context, initialDate: initial, firstDate: DateTime(2000), lastDate: DateTime(2100));
    if (picked == null || !mounted) return;
    setState(() { if (expected) { expectedCalvingDate = picked; } else { eventDate = picked; } });
  }

  Future<void> _save() async {
    if (animalId == null) return;
    final db = await FarmDatabase.instance.database;
    final now = DateTime.now().toIso8601String();
    await db.insert('breeding_records', {
      'animalId': animalId, 'eventType': eventType, 'eventDate': dateText(eventDate),
      'result': result, 'details': details.text.trim(), 'semenCode': semenCode.text.trim(),
      'expectedCalvingDate': expectedCalvingDate == null ? null : dateText(expectedCalvingDate!),
      'createdAt': now, 'updatedAt': now, 'syncKey': newSyncKey(),
    });
    details.clear(); semenCode.clear();
    if (!mounted) return;
    setState(() { expectedCalvingDate = null; eventDate = DateTime.now(); });
    await _load();
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('প্রজনন রেকর্ড সংরক্ষণ হয়েছে')));
  }

  Future<void> _delete(int id) async {
    final db = await FarmDatabase.instance.database;
    await db.delete('breeding_records', where: 'id = ?', whereArgs: [id]);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('প্রজনন ও গর্ভধারণ')),
      body: loading ? const Center(child: CircularProgressIndicator()) : ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (animals.isEmpty) const Text('প্রথমে গরুর তালিকায় একটি গরু যোগ করুন।'),
          DropdownButtonFormField<int>(
            value: animalId, decoration: const InputDecoration(labelText: 'গরু নির্বাচন', border: OutlineInputBorder()),
            items: animals.map((a) => DropdownMenuItem<int>(value: a['id'] as int, child: Text((a['tag'] ?? '').toString() + ' — ' + (a['name'] ?? '').toString()))).toList(),
            onChanged: (v) => setState(() => animalId = v),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            value: eventType, decoration: const InputDecoration(labelText: 'ঘটনার ধরন', border: OutlineInputBorder()),
            items: const ['Heat','কৃত্রিম প্রজনন (AI)','গর্ভধারণ পরীক্ষা','প্রসব','গর্ভপাত','অন্যান্য'].map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
            onChanged: (v) { if (v != null) setState(() => eventType = v); },
          ),
          OutlinedButton.icon(onPressed: () => _pickDate(expected: false), icon: const Icon(Icons.calendar_month), label: Text('ঘটনার তারিখ: ' + dateText(eventDate))),
          if (eventType == 'গর্ভধারণ পরীক্ষা')
            DropdownButtonFormField<String>(
              value: result, decoration: const InputDecoration(labelText: 'পরীক্ষার ফলাফল'),
              items: const ['অপেক্ষমাণ','গর্ভবতী','গর্ভবতী নয়','পুনরায় পরীক্ষা প্রয়োজন'].map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
              onChanged: (v) { if (v != null) setState(() => result = v); },
            ),
          if (eventType == 'কৃত্রিম প্রজনন (AI)')
            TextField(controller: semenCode, decoration: const InputDecoration(labelText: 'সিমেন/বুল কোড')),
          if (eventType == 'কৃত্রিম প্রজনন (AI)' || (eventType == 'গর্ভধারণ পরীক্ষা' && result == 'গর্ভবতী'))
            OutlinedButton.icon(onPressed: () => _pickDate(expected: true), icon: const Icon(Icons.event), label: Text('সম্ভাব্য প্রসব: ' + (expectedCalvingDate == null ? 'তারিখ নির্বাচন' : dateText(expectedCalvingDate!)))),
          TextField(controller: details, maxLines: 2, decoration: const InputDecoration(labelText: 'লক্ষণ, AI কর্মী/চিকিৎসক ও মন্তব্য')),
          const SizedBox(height: 12),
          FilledButton.icon(onPressed: animals.isEmpty ? null : _save, icon: const Icon(Icons.save), label: const Text('রেকর্ড সংরক্ষণ')),
          const Divider(height: 32),
          const Text('প্রজনন ইতিহাস', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          if (records.isEmpty) const Text('এখনো কোনো প্রজনন রেকর্ড নেই।'),
          ...records.map((r) => Card(child: ListTile(
            title: Text((r['eventType'] ?? '').toString() + ' — ' + (r['tag'] ?? '').toString()),
            subtitle: Text((r['eventDate'] ?? '').toString() + ' • ' + (r['result'] ?? '').toString() + '\n' + (r['details'] ?? '').toString() +
              ((r['semenCode'] ?? '').toString().isEmpty ? '' : '\nসিমেন: ' + (r['semenCode'] ?? '').toString()) +
              (r['expectedCalvingDate'] == null ? '' : '\nসম্ভাব্য প্রসব: ' + r['expectedCalvingDate'].toString())),
            isThreeLine: true, trailing: IconButton(tooltip: 'রেকর্ড মুছুন', icon: const Icon(Icons.delete_outline), onPressed: () => _delete(r['id'] as int)),
          ))),
        ],
      ),
    );
  }
}
