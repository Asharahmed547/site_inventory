import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'theme.dart';

class AiChatPage extends StatefulWidget {
  const AiChatPage({super.key});

  @override
  State<AiChatPage> createState() => _AiChatPageState();
}

class _AiChatPageState extends State<AiChatPage> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  bool _sending = false;

  static const _geminiKey = String.fromEnvironment('GEMINI_API_KEY');
  static const _grokKey = String.fromEnvironment('GROK_API_KEY');

  static const _groqModels = [
    'openai/gpt-oss-20b',
    'openai/gpt-oss-120b',
    'qwen/qwen3.8-27b',
  ];

  static const _geminiModels = [
    'gemini-2.5-flash',
    'gemini-2.5-flash-lite',
    'gemini-2.0-flash',
  ];

  // Static list so chat stays saved while switching tabs until app closes
  static final List<({bool isUser, String text})> _sessionMessages = [
    (
      isUser: false,
      text:
          'Ask any question about your site stock, daily usage, locations, or prices. I answer strictly from your live database.',
    ),
  ];

  static const _suggestions = [
    'How much cement is left across all sites?',
    "Show today's summary of all sites",
    'Where was cement used this week?',
    'Which site used the most steel?',
  ];

  String? _extractYear(String question) {
    final match = RegExp(r'\b(20\d{2})\b').firstMatch(question);
    return match?.group(1);
  }

  Future<String> _buildLiveInventoryContext(String question) async {
    final requestedYear = _extractYear(question);

    final futures = <Future<dynamic>>[
      supabase.from('sites').select('id, name, location, status'),
      supabase.from('items').select('id, name, unit, category'),
      supabase.from('stock_balance').select('*'),
      supabase
          .from('stock_entries')
          .select('*')
          .order('created_at', ascending: false)
          .limit(60),
    ];

    if (requestedYear != null) {
      final start = '$requestedYear-01-01';
      final end = '$requestedYear-12-31';
      futures.add(
        supabase
            .from('stock_entries')
            .select('*')
            .gte('entry_date', start)
            .lte('entry_date', end)
            .order('entry_date', ascending: false)
            .limit(150),
      );
    }

    final results = await Future.wait(futures);

    final sites = List<ItemMap>.from(results[0] as List);
    final items = List<ItemMap>.from(results[1] as List);
    final balances = List<ItemMap>.from(results[2] as List);
    final recentEntries = List<ItemMap>.from(results[3] as List);
    final yearEntries = requestedYear != null && results.length > 4
        ? List<ItemMap>.from(results[4] as List)
        : <ItemMap>[];

    final siteNames = {
      for (final s in sites) '${s['id']}': '${s['name']} (${s['status'] ?? 'active'})'
    };
    final itemInfo = {
      for (final i in items) '${i['id']}': '${i['name']} [${i['unit'] ?? ''}]'
    };

    String formatEntry(ItemMap e) {
      final sName = siteNames['${e['site_id']}'] ?? e['site_id'];
      final iName = itemInfo['${e['item_id']}'] ?? e['item_id'];
      return '- ${e['entry_date'] ?? e['created_at']}: $sName | $iName | ${jsonEncode(e)}';
    }

    final buf = StringBuffer()
      ..writeln('TODAY: ${DateTime.now().toIso8601String().split('T').first}')
      ..writeln('\nSITES:')
      ..writeln(sites
          .map((s) => '- ${s['name']} | location: ${s['location'] ?? 'N/A'} | status: ${s['status'] ?? 'active'}')
          .join('\n'))
      ..writeln('\nCURRENT STOCK BALANCE:')
      ..writeln(balances.isEmpty
          ? 'No stock balances yet.'
          : balances.map((b) {
              final sName = b['site_name'] ?? siteNames['${b['site_id']}'] ?? b['site_id'];
              final iName = b['item_name'] ?? itemInfo['${b['item_id']}'] ?? b['item_id'];
              return '- Site: $sName | Item: $iName | Data: ${jsonEncode(b)}';
            }).join('\n'))
      ..writeln('\nRECENT STOCK ENTRIES (Latest 60):')
      ..writeln(recentEntries.isEmpty
          ? 'No entries yet.'
          : recentEntries.map(formatEntry).join('\n'));

    if (requestedYear != null) {
      buf
        ..writeln('\nFILTERED ENTRIES FOR YEAR $requestedYear (${yearEntries.length} records):')
        ..writeln(yearEntries.isEmpty
            ? 'No stock entries found for year $requestedYear.'
            : yearEntries.map(formatEntry).join('\n'));
    }

    return buf.toString();
  }

  Future<String> _callGrokWithCascade(String systemPrompt, String question) async {
    Object? lastError;
    for (final model in _groqModels) {
      try {
        final res = await http
            .post(
              Uri.parse('https://api.groq.com/openai/v1/chat/completions'),
              headers: {
                'Content-Type': 'application/json',
                'Authorization': 'Bearer $_grokKey',
              },
              body: jsonEncode({
                'model': model,
                'messages': [
                  {'role': 'system', 'content': systemPrompt},
                  {'role': 'user', 'content': question},
                ],
                'temperature': 0.2,
                'max_tokens': 2048,
              }),
            )
            .timeout(const Duration(seconds: 20));

        if (res.statusCode == 200) {
          final decoded = jsonDecode(res.body) as ItemMap;
          final choices = decoded['choices'] as List?;
          if (choices != null && choices.isNotEmpty) {
            final firstChoice = choices.first as ItemMap;
            final message = firstChoice['message'] as ItemMap?;
            final text = message != null ? message['content'] : null;
            if (text != null && '$text'.trim().isNotEmpty) {
              return '$text'.trim();
            }
          }
          lastError = 'Groq ($model) empty content';
        } else {
          lastError = 'Groq ($model) HTTP ${res.statusCode}: ${res.body}';
        }
      } catch (e) {
        lastError = e;
      }
    }
    throw Exception('All Groq models failed: $lastError');
  }

  Future<String> _callGeminiWithCascade(String systemPrompt, String question) async {
    Object? lastError;
    for (final model in _geminiModels) {
      try {
        final uri = Uri.parse(
          'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=$_geminiKey',
        );
        final res = await http
            .post(
              uri,
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({
                'systemInstruction': {
                  'parts': [
                    {'text': systemPrompt}
                  ]
                },
                'contents': [
                  {
                    'role': 'user',
                    'parts': [
                      {'text': question}
                    ]
                  }
                ],
                'generationConfig': {
                  'temperature': 0.2,
                  'maxOutputTokens': 1024,
                },
              }),
            )
            .timeout(const Duration(seconds: 15));

        if (res.statusCode == 200) {
          final decoded = jsonDecode(res.body) as ItemMap;
          final candidates = decoded['candidates'] as List?;
          if (candidates != null && candidates.isNotEmpty) {
            final firstCandidate = candidates.first as ItemMap;
            final content = firstCandidate['content'] as ItemMap?;
            final parts = content != null ? content['parts'] as List? : null;
            if (parts != null && parts.isNotEmpty) {
              final firstPart = parts.first as ItemMap;
              final text = firstPart['text'];
              if (text != null && '$text'.trim().isNotEmpty) {
                return '$text'.trim();
              }
            }
          }
        }
        lastError = 'Gemini ($model) HTTP ${res.statusCode}';
      } catch (e) {
        lastError = e;
      }
    }
    throw Exception('All Gemini models failed: $lastError');
  }

  Future<void> _ask([String? preset]) async {
    final question = (preset ?? _input.text).trim();
    if (question.isEmpty || _sending) return;

    _input.clear();
    setState(() {
      _sessionMessages.add((isUser: true, text: question));
      _sending = true;
    });
    _scrollToBottom();

    try {
      final contextData = await _buildLiveInventoryContext(question);
      final systemPrompt = '''
You are the Site AI Assistant for Memon Real Estate construction inventory.
Answer strictly and accurately using ONLY the live database snapshot below.
Reply in the same language as the user (English, Roman Urdu, or Urdu). Keep responses concise, structured with bullet points when listing sites/materials, and show exact quantities and units. If data is missing, state it clearly without guessing.

$contextData
''';

      String? reply;
      Object? primaryError;

      if (_grokKey.isNotEmpty) {
        try {
          reply = await _callGrokWithCascade(systemPrompt, question);
        } catch (e) {
          primaryError = e;
        }
      }

      if (reply == null && _geminiKey.isNotEmpty) {
        try {
          reply = await _callGeminiWithCascade(systemPrompt, question);
        } catch (e) {
          throw Exception('${primaryError ?? ''}\n$e'.trim());
        }
      }

      if (reply == null) {
        throw Exception(
          primaryError ?? 'No API key configured. Pass GROK_API_KEY and/or GEMINI_API_KEY.',
        );
      }

      if (!mounted) return;
      setState(() => _sessionMessages.add((isUser: false, text: reply!)));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _sessionMessages.add((isUser: false, text: 'Error: $e'));
      });
    } finally {
      if (mounted) {
        setState(() => _sending = false);
        _scrollToBottom();
      }
    }
  }

  void _clearChat() {
    setState(() {
      _sessionMessages
        ..clear()
        ..add((
          isUser: false,
          text:
              'Ask any question about your site stock, daily usage, locations, or prices. I answer strictly from your live database.',
        ));
    });
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  void initState() {
    super.initState();
    _scrollToBottom();
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final border = Theme.of(context).colorScheme.outline;
    final surface = Theme.of(context).colorScheme.surface;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Site AI Assistant'),
        actions: [
          if (_sessionMessages.length > 1)
            IconButton(
              tooltip: 'Clear chat',
              onPressed: _sending ? null : _clearChat,
              icon: const Icon(LucideIcons.trash2, size: 18),
            ),
        ],
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: Column(
            children: [
              Expanded(
                child: ListView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.all(16),
                  itemCount: _sessionMessages.length + (_sending ? 1 : 0),
                  itemBuilder: (context, index) {
                    if (_sending && index == _sessionMessages.length) {
                      return Align(
                        alignment: Alignment.centerLeft,
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: surface,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: border),
                          ),
                          child: const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        ),
                      );
                    }

                    final msg = _sessionMessages[index];
                    return Align(
                      alignment:
                          msg.isUser ? Alignment.centerRight : Alignment.centerLeft,
                      child: Container(
                        constraints: const BoxConstraints(maxWidth: 580),
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 12),
                        decoration: BoxDecoration(
                          color: msg.isUser ? AppColors.brand : surface,
                          borderRadius: BorderRadius.circular(12),
                          border: msg.isUser ? null : Border.all(color: border),
                        ),
                        child: Text(
                          msg.text,
                          style: TextStyle(
                            fontSize: 14,
                            height: 1.4,
                            color: msg.isUser ? Colors.white : null,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              if (_sessionMessages.length <= 2)
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                  child: Row(
                    children: [
                      for (final q in _suggestions)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ActionChip(
                            label: Text(q),
                            onPressed: () => _ask(q),
                          ),
                        ),
                    ],
                  ),
                ),
              Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                decoration: BoxDecoration(
                  color: surface,
                  border: Border(top: BorderSide(color: border)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _input,
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => _ask(),
                        decoration: const InputDecoration(
                          hintText: 'Ask in English or Roman Urdu...',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton(
                      onPressed: _sending ? null : () => _ask(),
                      child: const Icon(LucideIcons.send, size: 18),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}