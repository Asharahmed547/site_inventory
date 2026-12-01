import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'theme.dart';
import 'export_service.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  List<ItemMap> _sites = [];
  List<ItemMap> _entries = [];
  String? _siteFilter;
  String _typeFilter = 'all'; // all, received, utilized
  bool _showDeleted = false;
  String _search = '';
  bool _loading = true;
  bool _priceEnabled = true;

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  Future<void> _loadAll() async {
    setState(() => _loading = true);
    try {
      final sites = await supabase.from('sites').select().order('name');
      final priceRow = await supabase
          .from('app_settings')
          .select()
          .eq('key', 'price_enabled')
          .maybeSingle();

      var query = supabase
          .from('stock_entries')
          .select('*, items(name, unit), sites(name)')
          .eq('is_deleted', _showDeleted);

      if (_siteFilter != null) {
        query = query.eq('site_id', _siteFilter!);
      }
      if (_typeFilter != 'all') {
        query = query.eq('entry_type', _typeFilter);
      }

      final rows = await query
          .order('entry_date', ascending: false)
          .order('created_at', ascending: false)
          .limit(300);

      if (!mounted) return;
      setState(() {
        _sites = List<ItemMap>.from(sites);
        _entries = List<ItemMap>.from(rows);
        _priceEnabled = priceRow == null ? true : priceRow['value'] != false;
      });
    } catch (_) {
      if (mounted) snack(context, "Couldn't load stock history.", isError: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _editEntry(ItemMap entry) async {
    final item = entry['items'] as ItemMap?;
    final isIn = entry['entry_type'] == 'received';
    final qtyCtrl = TextEditingController(text: fmtNum(entry['quantity']));
    final detailCtrl = TextEditingController(
      text: isIn ? '${entry['supplier'] ?? ''}' : '${entry['location'] ?? ''}',
    );
    final priceCtrl = TextEditingController(
      text: entry['price'] != null ? fmtNum(entry['price']) : '',
    );
    final noteCtrl = TextEditingController(text: '${entry['note'] ?? ''}');

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Text('Edit ${item?['name'] ?? 'entry'}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: qtyCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'Quantity',
                  suffixText: '${item?['unit'] ?? ''}',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: detailCtrl,
                decoration: InputDecoration(
                  labelText: isIn ? 'Supplier (optional)' : 'Used at location (optional)',
                ),
              ),
              if (_priceEnabled) ...[
                const SizedBox(height: 12),
                TextField(
                  controller: priceCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Rate per unit (optional)',
                    prefixText: 'Rs ',
                  ),
                ),
              ],
              const SizedBox(height: 12),
              TextField(
                controller: noteCtrl,
                decoration: const InputDecoration(labelText: 'Note (optional)'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Save changes'),
          ),
        ],
      ),
    );

    if (saved != true) return;
    final newQty = double.tryParse(qtyCtrl.text.trim());
    if (newQty == null || newQty <= 0) {
      if (mounted) snack(context, 'Quantity must be greater than 0.', isError: true);
      return;
    }

    try {
      final detailText = detailCtrl.text.trim();
      final noteText = noteCtrl.text.trim();
      final rateVal = priceCtrl.text.trim().isEmpty
          ? null
          : double.tryParse(priceCtrl.text.trim());

      await supabase.from('stock_entries').update({
        'quantity': newQty,
        if (isIn) 'supplier': detailText.isEmpty ? null : detailText,
        if (!isIn) 'location': detailText.isEmpty ? null : detailText,
        if (_priceEnabled) 'price': rateVal,
        'note': noteText.isEmpty ? null : noteText,
      }).eq('id', entry['id']);

      if (mounted) snack(context, 'Entry updated');
      await _loadAll();
    } catch (_) {
      if (mounted) snack(context, "Couldn't update entry.", isError: true);
    }
  }

  Future<void> _toggleSoftDelete(ItemMap entry) async {
    final restoring = _showDeleted;
    final item = entry['items'] as ItemMap?;
    final label = '${fmtNum(entry['quantity'])} ${item?['unit'] ?? ''} of ${item?['name'] ?? 'Item'}';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Text(restoring ? 'Restore entry?' : 'Delete entry?'),
        content: Text(
          restoring
              ? 'Restore "$label" back into active stock?'
              : 'Remove "$label" from active stock? You can restore it later from Deleted entries.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: restoring ? AppColors.brand : AppColors.danger,
            ),
            child: Text(restoring ? 'Restore entry' : 'Delete entry'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;
    try {
      await supabase
          .from('stock_entries')
          .update({'is_deleted': !restoring})
          .eq('id', entry['id']);
      if (mounted) snack(context, restoring ? 'Entry restored' : 'Entry deleted');
      await _loadAll();
    } catch (_) {
      if (mounted) snack(context, "Couldn't update entry.", isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _entries.where((e) {
      if (_search.isEmpty) return true;
      final q = _search.toLowerCase();
      final item = e['items'] as ItemMap?;
      return '${item?['name'] ?? ''}'.toLowerCase().contains(q) ||
          '${e['supplier'] ?? ''}'.toLowerCase().contains(q) ||
          '${e['location'] ?? ''}'.toLowerCase().contains(q) ||
          '${e['note'] ?? ''}'.toLowerCase().contains(q);
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Stock History'),
        actions: [
          IconButton(
            tooltip: 'Export Excel',
            icon: const Icon(LucideIcons.fileSpreadsheet, size: 18),
            onPressed: filtered.isEmpty
                ? null
                : () async {
                    final path = await ExportService.exportEntriesExcel(
                      filenamePrefix: 'Memon_Stock_History',
                      entries: filtered,
                      priceEnabled: _priceEnabled,
                    );
                    if (mounted) snack(context, 'Exported: $path');
                  },
          ),
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(LucideIcons.refreshCw, size: 18),
            onPressed: _loadAll,
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: AppSpacing.maxContentWidth),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      onChanged: (v) => setState(() => _search = v),
                      decoration: InputDecoration(
                        hintText: 'Search material, floor/location, supplier, note...',
                        prefixIcon: const Icon(LucideIcons.search, size: 18),
                        suffixIcon: _search.isNotEmpty
                            ? IconButton(
                                icon: const Icon(LucideIcons.x, size: 16),
                                onPressed: () => setState(() => _search = ''),
                              )
                            : null,
                      ),
                    ),
                    const SizedBox(height: 10),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          ChoiceChip(
                            label: Text('Active (${filtered.length})'),
                            selected: !_showDeleted && _typeFilter == 'all',
                            onSelected: (_) {
                              setState(() {
                                _showDeleted = false;
                                _typeFilter = 'all';
                              });
                              _loadAll();
                            },
                          ),
                          const SizedBox(width: 8),
                          ChoiceChip(
                            label: const Text('Received (IN)'),
                            selected: !_showDeleted && _typeFilter == 'received',
                            onSelected: (_) {
                              setState(() {
                                _showDeleted = false;
                                _typeFilter = 'received';
                              });
                              _loadAll();
                            },
                          ),
                          const SizedBox(width: 8),
                          ChoiceChip(
                            label: const Text('Utilized (OUT)'),
                            selected: !_showDeleted && _typeFilter == 'utilized',
                            onSelected: (_) {
                              setState(() {
                                _showDeleted = false;
                                _typeFilter = 'utilized';
                              });
                              _loadAll();
                            },
                          ),
                          const SizedBox(width: 8),
                          ChoiceChip(
                            label: const Text('Deleted entries'),
                            selected: _showDeleted,
                            onSelected: (_) {
                              setState(() => _showDeleted = true);
                              _loadAll();
                            },
                          ),
                        ],
                      ),
                    ),
                    if (_sites.length > 1) ...[
                      const SizedBox(height: 8),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            ChoiceChip(
                              label: const Text('All sites'),
                              selected: _siteFilter == null,
                              onSelected: (_) {
                                setState(() => _siteFilter = null);
                                _loadAll();
                              },
                            ),
                            const SizedBox(width: 8),
                            for (final s in _sites)
                              Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: ChoiceChip(
                                  label: Text('${s['name']}'),
                                  selected: _siteFilter == '${s['id']}',
                                  onSelected: (_) {
                                    setState(() => _siteFilter = '${s['id']}');
                                    _loadAll();
                                  },
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const Divider(),
              Expanded(
                child: _loading
                    ? const Padding(
                        padding: EdgeInsets.all(16),
                        child: SkeletonList(count: 6),
                      )
                    : filtered.isEmpty
                        ? Padding(
                            padding: const EdgeInsets.all(16),
                            child: EmptyStateView(
                              icon: LucideIcons.history,
                              title: _showDeleted
                                  ? 'No deleted entries'
                                  : 'No matching stock entries',
                              subtitle: _showDeleted
                                  ? 'Soft-deleted entries appear here so you can restore them.'
                                  : 'Adjust your filters or record a new stock entry.',
                            ),
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.all(16),
                            itemCount: filtered.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 8),
                            itemBuilder: (context, index) {
                              final e = filtered[index];
                              final isIn = e['entry_type'] == 'received';
                              final item = e['items'] as ItemMap?;
                              final site = e['sites'] as ItemMap?;
                              final color = isIn ? AppColors.success : AppColors.warning;

                              return Card(
                                child: ListTile(
                                  contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 16, vertical: 8),
                                  leading: Icon(
                                    isIn ? LucideIcons.arrowDownLeft : LucideIcons.arrowUpRight,
                                    color: color,
                                    size: 20,
                                  ),
                                  title: Text(
                                    '${item?['name'] ?? 'Material'} — ${fmtNum(e['quantity'])} ${item?['unit'] ?? ''}',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w600, fontSize: 15),
                                  ),
                                  subtitle: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const SizedBox(height: 2),
                                      Text('${site?['name'] ?? 'Site'} · ${e['entry_date']}'),
                                      if (isIn && e['supplier'] != null)
                                        Text('Supplier: ${e['supplier']}'),
                                      if (!isIn && e['location'] != null)
                                        Text('Used at: ${e['location']}'),
                                      if (_priceEnabled)
                                        Text(
                                          e['price'] != null
                                              ? 'Rate: Rs ${fmtNum(e['price'])}'
                                              : 'Price not entered',
                                          style: Theme.of(context).textTheme.bodySmall,
                                        ),
                                      if (e['note'] != null)
                                        Text('Note: ${e['note']}',
                                            style: Theme.of(context).textTheme.bodySmall),
                                    ],
                                  ),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (!_showDeleted)
                                        IconButton(
                                          tooltip: 'Edit entry',
                                          icon: const Icon(LucideIcons.pencil, size: 17),
                                          onPressed: () => _editEntry(e),
                                        ),
                                      IconButton(
                                        tooltip: _showDeleted ? 'Restore entry' : 'Delete entry',
                                        icon: Icon(
                                          _showDeleted
                                              ? LucideIcons.rotateCcw
                                              : LucideIcons.trash2,
                                          size: 17,
                                          color: _showDeleted
                                              ? AppColors.brand
                                              : AppColors.danger,
                                        ),
                                        onPressed: () => _toggleSoftDelete(e),
                                      ),
                                    ],
                                  ),
                                ),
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
}
