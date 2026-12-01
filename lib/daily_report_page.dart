import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';
import 'theme.dart';
import 'export_service.dart';

class DailyReportScreen extends StatefulWidget {
  const DailyReportScreen({super.key});

  @override
  State<DailyReportScreen> createState() => _DailyReportScreenState();
}

class _DailyReportScreenState extends State<DailyReportScreen> {
  List<ItemMap> _sites = [];
  String? _siteId;
  DateTime _date = DateTime.now();
  bool _loading = true;
  bool _savingLine = false;
  bool _priceEnabled = true;

  List<ItemMap> _entries = [];
  List<ItemMap> _balances = [];
  List<ItemMap> _items = [];
  Map<String, double> _requirements = {};
  String _bossWhatsapp = '';

  List<ItemMap> _progressLines = [];
  List<ItemMap> _workingLines = [];
  List<ItemMap> _manpowerLines = [];

  final _progressInput = TextEditingController();
  final _workingInput = TextEditingController();
  final _manpowerInput = TextEditingController();

  @override
  void initState() {
    super.initState();
    _initSites();
  }

  Future<void> _initSites() async {
    setState(() => _loading = true);
    try {
      final sites = await supabase.from('sites').select().order('name');
      final list = List<ItemMap>.from(sites);
      final active = list.where((s) => s['status'] == 'active').toList();
      _sites = list;
      if (active.isNotEmpty) {
        _siteId = '${active.first['id']}';
      } else if (list.isNotEmpty) {
        _siteId = '${list.first['id']}';
      }
      await _loadReportData();
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  ItemMap? get _selectedSite {
    for (final s in _sites) {
      if ('${s['id']}' == _siteId) return s;
    }
    return null;
  }

  Future<void> _loadReportData() async {
    if (_siteId == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    setState(() => _loading = true);
    try {
      final dateStr = dbDate(_date);

      final entryRows = await supabase
          .from('stock_entries')
          .select('*, items(name, unit), sites(name)')
          .eq('site_id', _siteId!)
          .eq('entry_date', dateStr)
          .eq('is_deleted', false)
          .order('created_at', ascending: false);

      // All entries up to selected date to compute date-accurate summary
      final uptoDateRows = await supabase
          .from('stock_entries')
          .select('item_id, entry_type, quantity, items(name, unit)')
          .eq('site_id', _siteId!)
          .lte('entry_date', dateStr)
          .eq('is_deleted', false);

      final itemRows = await supabase.from('items').select().order('name');

      // Date-specific planned requirements
      final reqRows = await supabase
          .from('item_requirements')
          .select()
          .eq('site_id', _siteId!)
          .eq('report_date', dateStr);

      final lineRows = await supabase
          .from('report_lines')
          .select()
          .eq('site_id', _siteId!)
          .eq('report_date', dateStr)
          .order('created_at');

      final settingsRows = await supabase.from('app_settings').select();

      final reqMap = <String, double>{};
      for (final r in reqRows) {
        reqMap['${r['item_id']}'] = (r['required_qty'] as num).toDouble();
      }

      // Build date-specific material summary rows
      final itemMeta = <String, ItemMap>{
        for (final i in itemRows) '${i['id']}': i,
      };
      final summaryMap = <String, ItemMap>{};

      void ensureSummaryItem(String itemId, {String? name, String? unit}) {
        summaryMap.putIfAbsent(itemId, () {
          final meta = itemMeta[itemId];
          return {
            'site_id': _siteId,
            'item_id': itemId,
            'item_name': name ?? meta?['name'] ?? 'Material',
            'unit': unit ?? meta?['unit'] ?? '',
            'total_received': 0.0,
            'total_utilized': 0.0,
            'balance': 0.0,
          };
        });
      }

      for (final e in uptoDateRows) {
        final itemId = '${e['item_id']}';
        final itemObj = e['items'] as ItemMap?;
        ensureSummaryItem(
          itemId,
          name: itemObj?['name']?.toString(),
          unit: itemObj?['unit']?.toString(),
        );
        final qty = (e['quantity'] as num?)?.toDouble() ?? 0.0;
        final row = summaryMap[itemId]!;
        if (e['entry_type'] == 'received') {
          row['total_received'] = (row['total_received'] as double) + qty;
        } else if (e['entry_type'] == 'utilized') {
          row['total_utilized'] = (row['total_utilized'] as double) + qty;
        }
        row['balance'] =
            (row['total_received'] as double) - (row['total_utilized'] as double);
      }

      // Also include items that only have a planned requirement set on this date
      for (final itemId in reqMap.keys) {
        ensureSummaryItem(itemId);
      }

      final computedBalances = summaryMap.values.toList()
        ..sort((a, b) =>
            '${a['item_name']}'.compareTo('${b['item_name']}'));

      String bossNum = '';
      bool priceOn = true;
      for (final s in settingsRows) {
        if (s['key'] == 'boss_whatsapp' && s['value'] != null) {
          bossNum = s['value'].toString().replaceAll(RegExp(r'[^0-9]'), '');
        }
        if (s['key'] == 'price_enabled') {
          priceOn = s['value'] != false;
        }
      }

      final allLines = List<ItemMap>.from(lineRows);

      if (!mounted) return;
      setState(() {
        _entries = List<ItemMap>.from(entryRows);
        _balances = computedBalances;
        _items = List<ItemMap>.from(itemRows);
        _requirements = reqMap;
        _bossWhatsapp = bossNum;
        _priceEnabled = priceOn;
        _progressLines = allLines.where((l) => l['kind'] == 'progress').toList();
        _workingLines = allLines.where((l) => l['kind'] == 'working').toList();
        _manpowerLines = allLines.where((l) => l['kind'] == 'manpower').toList();
      });
    } catch (_) {
      if (mounted) snack(context, "Couldn't load daily report.", isError: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _addReportLine(String kind, TextEditingController ctrl) async {
    final text = ctrl.text.trim();
    if (text.isEmpty || _siteId == null) return;
    setState(() => _savingLine = true);
    try {
      await supabase.from('report_lines').insert({
        'site_id': _siteId,
        'report_date': dbDate(_date),
        'kind': kind,
        'title': text,
      });
      ctrl.clear();
      await _loadReportData();
    } catch (_) {
      if (mounted) snack(context, "Couldn't add line. Try again.", isError: true);
    } finally {
      if (mounted) setState(() => _savingLine = false);
    }
  }

  Future<void> _removeReportLine(dynamic id) async {
    try {
      await supabase.from('report_lines').delete().eq('id', id);
      await _loadReportData();
    } catch (_) {
      if (mounted) snack(context, "Couldn't remove line.", isError: true);
    }
  }

  Future<void> _setRequirementDialog() async {
    if (_items.isEmpty || _siteId == null) return;
    String chosenItemId = '${_items.first['id']}';
    final qtyCtrl = TextEditingController(
      text: _requirements[chosenItemId] != null ? fmtNum(_requirements[chosenItemId]) : '',
    );

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final currentItem = _items.firstWhere(
            (i) => '${i['id']}' == chosenItemId,
            orElse: () => _items.first,
          );
          return AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            title: Text('Set requirement (${showDate(_date)})'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: chosenItemId,
                  decoration: const InputDecoration(labelText: 'Material'),
                  items: [
                    for (final i in _items)
                      DropdownMenuItem(
                        value: '${i['id']}',
                        child: Text('${i['name']} (${i['unit']})'),
                      ),
                  ],
                  onChanged: (val) {
                    if (val == null) return;
                    setDialogState(() {
                      chosenItemId = val;
                      qtyCtrl.text =
                          _requirements[val] != null ? fmtNum(_requirements[val]) : '';
                    });
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: qtyCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: 'Required quantity',
                    suffixText: '${currentItem['unit']}',
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Save requirement'),
              ),
            ],
          );
        },
      ),
    );

    if (saved != true) return;
    final val = double.tryParse(qtyCtrl.text.trim());
    if (val == null || val < 0) {
      if (mounted) snack(context, 'Enter a valid quantity.', isError: true);
      return;
    }

    try {
      await supabase.from('item_requirements').upsert({
        'site_id': _siteId,
        'item_id': chosenItemId,
        'report_date': dbDate(_date),
        'required_qty': val,
      }, onConflict: 'site_id,item_id,report_date');
      if (mounted) snack(context, 'Requirement updated for ${showDate(_date)}');
      await _loadReportData();
    } catch (_) {
      if (mounted) snack(context, "Couldn't save requirement.", isError: true);
    }
  }

  String _buildWhatsAppSummary() {
    final siteName = _selectedSite?['name'] ?? 'Site';
    final received = _entries.where((e) => e['entry_type'] == 'received').toList();
    final utilized = _entries.where((e) => e['entry_type'] == 'utilized').toList();

    final buf = StringBuffer();
    buf.writeln('*MEMON REAL ESTATE*');
    buf.writeln('Daily Progress Report');
    buf.writeln('Site: *$siteName*');
    buf.writeln('Date: *${showDate(_date)}*');
    buf.writeln('-------------------------');

    buf.writeln('*1. MATERIAL SUMMARY*');
    if (_balances.isEmpty) {
      buf.writeln('• Nill');
    } else {
      for (final b in _balances) {
        final req = _requirements['${b['item_id']}'];
        final reqPart = req != null ? 'Req: ${fmtNum(req)} | ' : '';
        buf.writeln(
          '• *${b['item_name']}* (${b['unit']}): ${reqPart}In: ${fmtNum(b['total_received'])} | Out: ${fmtNum(b['total_utilized'])} | Bal: *${fmtNum(b['balance'])}*',
        );
      }
    }
    buf.writeln('');

    buf.writeln('*2. TODAY\'S MATERIAL ACTIVITY*');
    if (received.isEmpty && utilized.isEmpty) {
      buf.writeln('• Nill');
    } else {
      for (final r in received) {
        final item = r['items'] as ItemMap?;
        final sup = r['supplier'] != null ? ' (${r['supplier']})' : '';
        buf.writeln('• IN: ${item?['name']} ${fmtNum(r['quantity'])} ${item?['unit']}$sup');
      }
      for (final u in utilized) {
        final item = u['items'] as ItemMap?;
        final loc = u['location'] != null ? ' @ ${u['location']}' : '';
        buf.writeln('• OUT: ${item?['name']} ${fmtNum(u['quantity'])} ${item?['unit']}$loc');
      }
    }
    buf.writeln('');

    buf.writeln('*3. PROGRESS*');
    if (_progressLines.isEmpty) {
      buf.writeln('• Nill');
    } else {
      for (final p in _progressLines) {
        buf.writeln('• ${p['title']}');
      }
    }
    buf.writeln('');

    buf.writeln('*4. WORKING*');
    if (_workingLines.isEmpty) {
      buf.writeln('• Nill');
    } else {
      for (final w in _workingLines) {
        buf.writeln('• ${w['title']}');
      }
    }
    buf.writeln('');

    buf.writeln('*5. MAN POWER*');
    if (_manpowerLines.isEmpty) {
      buf.writeln('• Nill');
    } else {
      for (final m in _manpowerLines) {
        buf.writeln('• ${m['title']}');
      }
    }

    return buf.toString();
  }

  Future<void> _sendToBoss() async {
    final text = _buildWhatsAppSummary();
    final encoded = Uri.encodeComponent(text);
    final url = Uri.parse(
      _bossWhatsapp.isNotEmpty
          ? 'https://wa.me/$_bossWhatsapp?text=$encoded'
          : 'https://wa.me/?text=$encoded',
    );
    if (await canLaunchUrl(url)) {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    } else {
      await Clipboard.setData(ClipboardData(text: text));
      if (mounted) snack(context, 'Report copied. Paste it in WhatsApp.');
    }
  }

  @override
  void dispose() {
    _progressInput.dispose();
    _workingInput.dispose();
    _manpowerInput.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Daily Progress Report'),
        actions: [
          IconButton(
            tooltip: 'Set required quantities',
            icon: const Icon(LucideIcons.slidersHorizontal, size: 18),
            onPressed: _setRequirementDialog,
          ),
          IconButton(
            tooltip: 'Export PDF',
            icon: const Icon(LucideIcons.fileText, size: 18),
            onPressed: _siteId == null
                ? null
                : () => ExportService.exportDailyReportPdf(
                      siteName: '${_selectedSite?['name'] ?? 'Site'}',
                      date: _date,
                      balances: _balances,
                      requirements: _requirements,
                      entries: _entries,
                      progressLines: _progressLines,
                      workingLines: _workingLines,
                      manpowerLines: _manpowerLines,
                      priceEnabled: _priceEnabled,
                    ),
          ),
          IconButton(
            tooltip: 'Export Excel',
            icon: const Icon(LucideIcons.fileSpreadsheet, size: 18),
            onPressed: _entries.isEmpty
                ? null
                : () async {
                    final path = await ExportService.exportEntriesExcel(
                      filenamePrefix: 'Report_${_selectedSite?['name'] ?? 'Site'}',
                      entries: _entries,
                      priceEnabled: _priceEnabled,
                    );
                    if (mounted) snack(context, 'Exported: $path');
                  },
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: AppSpacing.maxContentWidth),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Row(
                children: [
                  Expanded(
                    child: SelectField(
                      label: 'Site',
                      value: _selectedSite?['name']?.toString(),
                      onTap: () async {
                        final id = await pickOne(
                          context,
                          'Select site',
                          [for (final s in _sites) MapEntry('${s['id']}', '${s['name']}')],
                        );
                        if (id != null) {
                          setState(() => _siteId = id);
                          _loadReportData();
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: SelectField(
                      label: 'Date',
                      value: showDate(_date),
                      icon: LucideIcons.calendar,
                      onTap: () async {
                        final d = await showDatePicker(
                          context: context,
                          initialDate: _date,
                          firstDate: DateTime(2020),
                          lastDate: DateTime.now().add(const Duration(days: 1)),
                        );
                        if (d != null) {
                          setState(() => _date = d);
                          _loadReportData();
                        }
                      },
                    ),
                  ),
                ],
              ),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.only(top: 16),
                  child: SkeletonList(count: 4),
                )
              else ...[
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: Text('Material summary',
                          style: Theme.of(context).textTheme.titleMedium),
                    ),
                    TextButton.icon(
                      onPressed: _setRequirementDialog,
                      icon: const Icon(LucideIcons.pencil, size: 15),
                      label: const Text('Set required'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (_balances.isEmpty)
                  const EmptyStateView(
                    icon: LucideIcons.packageOpen,
                    title: 'No material balance on this site',
                    subtitle: 'Record Received or Utilized stock from the Dashboard.',
                  )
                else
                  Card(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: DataTable(
                        headingRowHeight: 42,
                        dataRowMinHeight: 44,
                        dataRowMaxHeight: 48,
                        columns: const [
                          DataColumn(label: Text('Material')),
                          DataColumn(label: Text('Required'), numeric: true),
                          DataColumn(label: Text('Received'), numeric: true),
                          DataColumn(label: Text('Utilized'), numeric: true),
                          DataColumn(label: Text('Balance'), numeric: true),
                        ],
                        rows: [
                          for (final b in _balances)
                            DataRow(
                              cells: [
                                DataCell(Text('${b['item_name']} (${b['unit']})',
                                    style: const TextStyle(fontWeight: FontWeight.w600))),
                                DataCell(Text(_requirements['${b['item_id']}'] != null
                                    ? fmtNum(_requirements['${b['item_id']}'])
                                    : 'Nill')),
                                DataCell(Text(fmtNum(b['total_received']))),
                                DataCell(Text(fmtNum(b['total_utilized']))),
                                DataCell(
                                  Text(
                                    fmtNum(b['balance']),
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      color: ((b['balance'] as num?)?.toDouble() ?? 0) < 0
                                          ? AppColors.warning
                                          : AppColors.brand,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ),
                const SizedBox(height: 20),
                _ReportLineEditor(
                  title: 'Progress',
                  hint: 'e.g. 1st floor: Completed',
                  lines: _progressLines,
                  controller: _progressInput,
                  saving: _savingLine,
                  onAdd: () => _addReportLine('progress', _progressInput),
                  onDelete: _removeReportLine,
                ),
                const SizedBox(height: 16),
                _ReportLineEditor(
                  title: 'Working',
                  hint: 'e.g. Model B type under progress in 4th floor',
                  lines: _workingLines,
                  controller: _workingInput,
                  saving: _savingLine,
                  onAdd: () => _addReportLine('working', _workingInput),
                  onDelete: _removeReportLine,
                ),
                const SizedBox(height: 16),
                _ReportLineEditor(
                  title: 'Man power',
                  hint: 'e.g. 4th floor masonry: 1 mistri + 1 labour',
                  lines: _manpowerLines,
                  controller: _manpowerInput,
                  saving: _savingLine,
                  onAdd: () => _addReportLine('manpower', _manpowerInput),
                  onDelete: _removeReportLine,
                ),
                const SizedBox(height: 20),
                Text("Today's material entries (${showDate(_date)})",
                    style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                if (_entries.isEmpty)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text('Nill — no material entries on ${showDate(_date)}.',
                          style: Theme.of(context).textTheme.bodySmall),
                    ),
                  )
                else
                  Card(
                    child: Column(
                      children: [
                        for (int i = 0; i < _entries.length; i++) ...[
                          if (i > 0) const Divider(),
                          _DailyEntryRow(entry: _entries[i]),
                        ],
                      ],
                    ),
                  ),
                const SizedBox(height: 24),
                ElevatedButton.icon(
                  onPressed: _sendToBoss,
                  style: ElevatedButton.styleFrom(backgroundColor: AppColors.success),
                  icon: const Icon(LucideIcons.send, size: 18),
                  label: Text(
                    _bossWhatsapp.isNotEmpty
                        ? 'Send to Boss on WhatsApp'
                        : 'Send report on WhatsApp',
                  ),
                ),
                const SizedBox(height: 24),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ReportLineEditor extends StatelessWidget {
  final String title;
  final String hint;
  final List<ItemMap> lines;
  final TextEditingController controller;
  final bool saving;
  final VoidCallback onAdd;
  final ValueChanged<dynamic> onDelete;

  const _ReportLineEditor({
    required this.title,
    required this.hint,
    required this.lines,
    required this.controller,
    required this.saving,
    required this.onAdd,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: controller,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(hintText: hint),
                onSubmitted: (_) => onAdd(),
              ),
            ),
            const SizedBox(width: 8),
            ElevatedButton(
              onPressed: saving ? null : onAdd,
              child: const Text('Add'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (lines.isEmpty)
          Padding(
            padding: const EdgeInsets.only(left: 4),
            child: Text('Nill', style: Theme.of(context).textTheme.bodySmall),
          )
        else
          Card(
            child: Column(
              children: [
                for (int i = 0; i < lines.length; i++) ...[
                  if (i > 0) const Divider(),
                  ListTile(
                    dense: true,
                    title: Text('${lines[i]['title']}'),
                    trailing: IconButton(
                      tooltip: 'Remove line',
                      icon: const Icon(LucideIcons.x, size: 16, color: AppColors.danger),
                      onPressed: () => onDelete(lines[i]['id']),
                    ),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

class _DailyEntryRow extends StatelessWidget {
  final ItemMap entry;
  const _DailyEntryRow({required this.entry});

  @override
  Widget build(BuildContext context) {
    final isIn = entry['entry_type'] == 'received';
    final item = entry['items'] as ItemMap?;
    final color = isIn ? AppColors.success : AppColors.warning;

    return ListTile(
      leading: Icon(
        isIn ? LucideIcons.arrowDownLeft : LucideIcons.arrowUpRight,
        color: color,
        size: 18,
      ),
      title: Text(
        '${item?['name'] ?? 'Material'} — ${fmtNum(entry['quantity'])} ${item?['unit'] ?? ''}',
        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
      ),
      subtitle: Text(
        isIn
            ? (entry['supplier'] != null ? 'Supplier: ${entry['supplier']}' : 'Received')
            : (entry['location'] != null ? 'Used at: ${entry['location']}' : 'Utilized'),
        style: Theme.of(context).textTheme.bodySmall,
      ),
    );
  }
}