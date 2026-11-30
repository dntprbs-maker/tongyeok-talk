import 'package:flutter/material.dart';

import 'translation_report_api.dart';

class TranslationReviewScreen extends StatefulWidget {
  const TranslationReviewScreen({super.key});

  @override
  State<TranslationReviewScreen> createState() =>
      _TranslationReviewScreenState();
}

class _TranslationReviewScreenState extends State<TranslationReviewScreen> {
  bool _history = false;
  late var _result = translationReportApi({'action': 'list'});

  void _reload({required bool history}) => setState(() {
    _history = history;
    _result = translationReportApi({'action': history ? 'history' : 'list'});
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('번역 검수 · 마도 전용')),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 740),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('신고 목록')),
                  ButtonSegment(value: true, label: Text('사전 등록 이력')),
                ],
                selected: {_history},
                onSelectionChanged: (value) => _reload(history: value.single),
              ),
            ),
            Expanded(
              child: FutureBuilder(
                future: _result,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return Center(
                      child: TextButton(
                        onPressed: () => _reload(history: _history),
                        child: const Text('목록을 열지 못했어요. 다시 시도'),
                      ),
                    );
                  }
                  if (!snapshot.hasData)
                    return const Center(child: CircularProgressIndicator());
                  final records =
                      (snapshot.data!['records'] as List)
                          .cast<Map<String, dynamic>>();
                  if (records.isEmpty)
                    return const Center(child: Text('등록된 기록이 없습니다.'));
                  return ListView(
                    children: [
                      for (final record in records)
                        if (_history &&
                            record['provenance'] == 'variant_candidate')
                          ExpansionTile(
                            title: Text(record['original'] as String),
                            subtitle: Text('합산 ${record['count']}회 · 검수 대기'),
                            children: [
                              for (final variant
                                  in (record['variants']
                                          as Map<String, dynamic>)
                                      .entries)
                                ListTile(
                                  title: Text(
                                    variant.value['original'] as String,
                                  ),
                                  subtitle: Text(
                                    '${variant.value['count']}회 · ${variant.value['translation']}',
                                  ),
                                  onTap: () async {
                                    await Navigator.push<void>(
                                      context,
                                      MaterialPageRoute(
                                        builder:
                                            (_) => _ReviewMessage(
                                              reportId: record['id'] as String,
                                              variantId: variant.key,
                                              message:
                                                  variant.value
                                                      as Map<String, dynamic>,
                                            ),
                                      ),
                                    );
                                    if (mounted) _reload(history: true);
                                  },
                                ),
                            ],
                          )
                        else if (_history)
                          ListTile(
                            title: Text(record['original'] as String),
                            subtitle: Text(record['translation'] as String),
                            trailing: Text(
                              record['provenance'] == 'reviewed'
                                  ? '검수'
                                  : '자동 등록',
                            ),
                          )
                        else
                          for (final message
                              in (record['flagged'] as List)
                                  .cast<Map<String, dynamic>>())
                            ListTile(
                              title: Text(message['translation'] as String),
                              subtitle: Text(message['original'] as String),
                              trailing: const Icon(Icons.chevron_right),
                              onTap: () async {
                                await Navigator.push<void>(
                                  context,
                                  MaterialPageRoute(
                                    builder:
                                        (_) => _ReviewMessage(
                                          reportId: record['id'] as String,
                                          message: message,
                                        ),
                                  ),
                                );
                                if (mounted) _reload(history: false);
                              },
                            ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _ReviewMessage extends StatefulWidget {
  const _ReviewMessage({
    required this.reportId,
    required this.message,
    this.variantId,
  });
  final String reportId;
  final String? variantId;
  final Map<String, dynamic> message;

  @override
  State<_ReviewMessage> createState() => _ReviewMessageState();
}

class _ReviewMessageState extends State<_ReviewMessage> {
  final _translation = TextEditingController();
  final _reason = TextEditingController();
  Future<Map<String, dynamic>>? _context;
  bool _saving = false;
  bool _failed = false;

  @override
  void dispose() {
    _translation.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<void> _approve() async {
    if (_translation.text.trim().isEmpty || _saving) return;
    setState(() {
      _saving = true;
      _failed = false;
    });
    try {
      await translationReportApi({
        if (widget.variantId != null) ...{
          'action': 'approveVariant',
          'historyId': widget.reportId,
          'variantId': widget.variantId,
        } else ...{
          'action': 'approve',
          'reportId': widget.reportId,
          'messageId': widget.message['id'],
        },
        'translation': _translation.text,
        'reason': _reason.text,
      });
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted)
        setState(() {
          _saving = false;
          _failed = true;
        });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('신고 문장 검수')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text('신고된 원문'),
        Text(widget.message['original'] as String),
        const SizedBox(height: 12),
        const Text('신고 당시 번역'),
        Text(widget.message['translation'] as String),
        if (widget.variantId == null)
          ExpansionTile(
            title: const Text('신고 시점까지 전체 대화'),
            onExpansionChanged: (open) {
              if (open)
                setState(() {
                  _context ??= translationReportApi({
                    'action': 'context',
                    'reportId': widget.reportId,
                  });
                });
            },
            children: [
              if (_context != null)
                FutureBuilder(
                  future: _context,
                  builder: (_, snapshot) {
                    if (snapshot.hasError) return const Text('대화를 불러오지 못했습니다.');
                    if (!snapshot.hasData)
                      return const LinearProgressIndicator();
                    return Column(
                      children: [
                        for (final message
                            in snapshot.data!['messages'] as List)
                          ListTile(
                            leading:
                                message['id'] == widget.message['id']
                                    ? const Icon(Icons.flag)
                                    : null,
                            title: Text(message['original'] as String),
                            subtitle: Text(message['translation'] as String),
                          ),
                      ],
                    );
                  },
                ),
            ],
          ),
        TextField(
          controller: _translation,
          decoration: const InputDecoration(labelText: '수정 번역'),
          maxLength: 2000,
        ),
        TextField(
          controller: _reason,
          decoration: const InputDecoration(labelText: '오역 이유'),
          maxLength: 1000,
        ),
        if (_failed) const Text('사전에 반영하지 못했습니다.'),
        FilledButton(
          onPressed: _saving ? null : _approve,
          child: const Text('사전에 반영'),
        ),
      ],
    ),
  );
}
