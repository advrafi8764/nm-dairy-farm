import 'package:flutter/material.dart';

class IdealFeedPage extends StatefulWidget {
  const IdealFeedPage({super.key});

  @override
  State<IdealFeedPage> createState() => _IdealFeedPageState();
}

class _IdealFeedPageState extends State<IdealFeedPage> {
  double _batchKg = 100;

  // Draft formulas only. Final rations must be checked against ingredient analysis.
  static const List<Map<String, dynamic>> _mixes = [
    {
      'title': 'দুধেল গাভী (৯–১২ লিটার/দিন)',
      'purpose': 'প্রাপ্তবয়স্ক গাভীর জন্য প্রাথমিক কনসেনট্রেট মিক্স',
      'daily': 'প্রাথমিকভাবে ৪–৫ কেজি/দিন; দুধ, ওজন, ঘাস ও শরীরের অবস্থা দেখে সমন্বয় করুন।',
      'items': [
        ['ভাঙা ভুট্টা', 29.5],
        ['গমের ভুসি', 29.5],
        ['সরিষার খৈল', 20.0],
        ['সয়াবিন মিল', 10.0],
        ['রাইস পলিশ/কুঁড়া', 8.5],
        ['DCP', 1.0],
        ['লবণ', 0.5],
        ['মিনারেল মিক্স', 1.0],
      ],
      'note': 'সকাল-বিকালে ভাগ করে দিন। ঘাসের পুষ্টিমান ও দুধের পরিমাণ অনুযায়ী পূর্ণ রেশন হিসাব করতে হবে।',
    },
    {
      'title': 'বাছুর স্টার্টার (৩–৬ মাস)',
      'purpose': 'স্টার্টার খেতে শেখা ও দুধ ছাড়ানোর পর্যায়ের বাছুরের জন্য খসড়া',
      'daily': 'অল্প দিয়ে শুরু করে ধীরে বাড়ান; বয়স, ওজন, দুধ গ্রহণ ও স্টার্টার খাওয়ার ওপর পরিমাণ নির্ভর করবে।',
      'items': [
        ['ভাঙা ভুট্টা', 30.0],
        ['গমের ভুসি', 24.0],
        ['সয়াবিন মিল', 20.0],
        ['সরিষার খৈল', 15.0],
        ['রাইস পলিশ/কুঁড়া', 8.5],
        ['DCP', 1.0],
        ['লবণ', 0.5],
        ['মিনারেল মিক্স', 1.0],
      ],
      'note': 'এটি দুধের বিকল্প নয়। খুব ছোট বা দুধনির্ভর বাছুরকে শুধু এই মিক্সে রাখা যাবে না। পরিষ্কার পানি দিন।',
    },
    {
      'title': 'বাড়ন্ত ষাঁড় / ওজন বৃদ্ধি',
      'purpose': '৬ মাসের বেশি বয়সী বাড়ন্ত গরুর জন্য প্রাথমিক মিক্স',
      'daily': 'ওজন, দৈনিক বৃদ্ধির লক্ষ্য ও ঘাসের মান অনুযায়ী পরিমাণ নির্ধারণ করুন।',
      'items': [
        ['ভাঙা ভুট্টা', 30.0],
        ['গমের ভুসি', 29.0],
        ['সরিষার খৈল', 18.0],
        ['সয়াবিন মিল', 12.0],
        ['রাইস পলিশ/কুঁড়া', 8.5],
        ['DCP', 1.0],
        ['লবণ', 0.5],
        ['মিনারেল মিক্স', 1.0],
      ],
      'note': 'প্রতি ৩০ দিনে ওজন মাপুন। পর্যাপ্ত ঘাস, আঁশ ও পানি নিশ্চিত করুন; শুধু ভুট্টা বা খৈল বাড়াবেন না।',
    },
    {
      'title': 'গর্ভবতী গাভী',
      'purpose': 'বিশেষত গর্ভের শেষ ২–৩ মাসের জন্য খসড়া কনসেনট্রেট মিক্স',
      'daily': 'গাভীর ওজন, গর্ভের মাস, শরীরের অবস্থা এবং দুধ দেয় কি না—এসব দেখে পশুপুষ্টিবিদের মাধ্যমে পরিমাণ ঠিক করুন।',
      'items': [
        ['ভাঙা ভুট্টা', 28.0],
        ['গমের ভুসি', 34.0],
        ['সরিষার খৈল', 20.0],
        ['সয়াবিন মিল', 5.0],
        ['রাইস পলিশ/কুঁড়া', 10.5],
        ['DCP', 1.0],
        ['লবণ', 0.5],
        ['মিনারেল মিক্স', 1.0],
      ],
      'note': 'অতিরিক্ত মোটা হতে দেবেন না। প্রসবের আগে খাদ্য ধীরে পরিবর্তন করুন; DCP বা মিনারেল নিজের সিদ্ধান্তে বাড়াবেন না।',
    },
  ];

  Widget _buildMixCard(Map<String, dynamic> mix) {
    final items = mix['items'] as List;
    final totalPercent = items.fold<double>(
      0,
      (sum, item) => sum + (item[1] as num).toDouble(),
    );

    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              mix['title'] as String,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 5),
            Text(mix['purpose'] as String),
            const SizedBox(height: 12),
            const Text(
              'উপাদানভিত্তিক মিক্স চার্ট',
              style: TextStyle(fontWeight: FontWeight.bold, color: Colors.green),
            ),
            const SizedBox(height: 6),
            Table(
              border: TableBorder.all(color: Colors.black12),
              columnWidths: const {
                0: FlexColumnWidth(2.5),
                1: FlexColumnWidth(1),
                2: FlexColumnWidth(1.2),
              },
              children: [
                const TableRow(
                  decoration: BoxDecoration(color: Color(0xFFE8F5E9)),
                  children: [
                    Padding(
                      padding: EdgeInsets.all(7),
                      child: Text('উপাদান', style: TextStyle(fontWeight: FontWeight.bold)),
                    ),
                    Padding(
                      padding: EdgeInsets.all(7),
                      child: Text('%', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.bold)),
                    ),
                    Padding(
                      padding: EdgeInsets.all(7),
                      child: Text('কেজি', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.bold)),
                    ),
                  ],
                ),
                ...items.map((item) {
                  final percent = (item[1] as num).toDouble();
                  return TableRow(
                    children: [
                      Padding(padding: const EdgeInsets.all(7), child: Text(item[0] as String)),
                      Padding(padding: const EdgeInsets.all(7), child: Text(percent.toStringAsFixed(1), textAlign: TextAlign.center)),
                      Padding(padding: const EdgeInsets.all(7), child: Text((percent * _batchKg / 100).toStringAsFixed(2), textAlign: TextAlign.center)),
                    ],
                  );
                }),
                TableRow(
                  decoration: const BoxDecoration(color: Color(0xFFF1F8E9)),
                  children: [
                    const Padding(padding: EdgeInsets.all(7), child: Text('মোট', style: TextStyle(fontWeight: FontWeight.bold))),
                    Padding(padding: const EdgeInsets.all(7), child: Text(totalPercent.toStringAsFixed(1), textAlign: TextAlign.center)),
                    Padding(padding: const EdgeInsets.all(7), child: Text((totalPercent * _batchKg / 100).toStringAsFixed(2), textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.bold))),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text('দৈনিক খাওয়ানোর নির্দেশনা: ${mix['daily']}'),
            const SizedBox(height: 6),
            Text('বিশেষ নির্দেশনা: ${mix['note']}'),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('আদর্শ খাদ্য ও Mix Chart')),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('কত কেজি মিক্স তৈরি করবেন?', style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  Text('${_batchKg.toStringAsFixed(0)} কেজি'),
                  Slider(
                    value: _batchKg,
                    min: 10,
                    max: 500,
                    divisions: 49,
                    label: '${_batchKg.toStringAsFixed(0)} কেজি',
                    onChanged: (value) => setState(() => _batchKg = value),
                  ),
                  const Text('স্লাইডার বদলালে প্রতিটি উপাদানের কেজি স্বয়ংক্রিয়ভাবে হিসাব হবে।'),
                ],
              ),
            ),
          ),
          const Card(
            child: Padding(
              padding: EdgeInsets.all(14),
              child: Text(
                'সতর্কতা: এগুলো প্রাথমিক খসড়া অনুপাত, পরীক্ষিত বা ল্যাব-ফর্মুলেটেড পূর্ণ রেশন নয়। কাঁচামালের পুষ্টিমান, আর্দ্রতা, গরুর ওজন, দুধ, গর্ভাবস্থা ও ঘাসের পরিমাণ যাচাই করে পশুপুষ্টিবিদ/ভেটেরিনারিয়ানের অনুমোদন নিয়ে ব্যবহার করুন।',
                style: TextStyle(height: 1.4, fontWeight: FontWeight.w600),
              ),
            ),
          ),
          ..._mixes.map(_buildMixCard),
          const Card(
            child: Padding(
              padding: EdgeInsets.all(14),
              child: Text(
                'এই খসড়ায় DDGS নেই। মিনারেল মিক্স ১% রাখা হয়েছে—আপনার পণ্যের লেবেলে ভিন্ন নির্দেশ থাকলে লেবেল অনুসরণ করুন। DCP ও লবণের পরিমাণও স্থানীয় কাঁচামালের বিশ্লেষণ অনুযায়ী যাচাই করতে হবে।',
                style: TextStyle(height: 1.4),
              ),
            ),
          ),
        ],
      ),
    );
  }
}