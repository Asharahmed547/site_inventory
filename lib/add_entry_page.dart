import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'theme.dart';
import 'add_item_page.dart';

class AddEntryPage extends StatefulWidget {
  final List<ItemMap> sites;
  final List<ItemMap> items;
  const AddEntryPage({super.key, required this.sites, required this.items});

  @override
  State<AddEntryPage> createState() => _AddEntryPageState();
}

class _AddEntryPageState extends State<AddEntryPage> {
  late List<ItemMap> _items;
  late List<ItemMap> _sites;
  String? _siteId;
  String? _itemId;
  String _type = 'received';
  DateTime _date = DateTime.now();

  final _qty = TextEditingController();
  final _location = TextEditingController();
  final _price = TextEditingController();
  final _supplier = TextEditingController();
  final _note = TextEditingController();

  List<String> _knownLocations = [];
  double? _currentStock;
  bool _priceEnabled = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _items = List.of(widget.items);
    _sites = widget.sites.where((s) => s['status'] == 'active').toList();
    if (_sites.length == 1) {
      _siteId = '${_sites.first['id']}';
      _loadLocations();
    }
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    try {
      final row = await supabase
          .from('app_settings')
          .select()
          .eq('key', 'price_enabled')
          .maybeSingle();
      if (!mounted) return;
      setState(() => _priceEnabled = row == null ? true : row['value'] != false);
    } catch (_) {}
  }

  Future<void> _loadLocations() async {
    final id = _siteId;
    if (id == null) return;
    try {
      final rows = await supabase
          .from('locations')
          .select('name')
          .eq('site_id', id)
          .order('name');
      if (!mounted) return;
      setState(() {
        _knownLocations = rows.map<String>((r) => '${r['name']}').toList();
      });
    } catch (_) {}
  }

  Future<void> _loadCurrentStock() async {
    if (_siteId == null || _itemId == null) {
      setState(() => _currentStock = null);
      return;
    }
    try {
      final row = await supabase
          .from('stock_balance')
          .select('balance')
          .eq('site_id', _siteId!)
          .eq('item_id', _itemId!)
          .maybeSingle();
      if (!mounted) return;
      setState(() {
        _currentStock = row == null ? 0 : (row['balance'] as num).toDouble();
      });
    } catch (_) {}
  }

  ItemMap? get _site {
    for (final s in _sites) {
      if ('${s['id']}' == _siteId) return s;
    }
    return null;
  }

  ItemMap? get _item {
    for (final i in _items) {
      if ('${i['id']}' == _itemId) return i;
    }
    return null;
  }

  double? get _qtyValue => double.tryParse(_qty.text.trim().replaceAll(',', ''));
  double? get _rateValue => _price.text.trim().isEmpty
      ? null
      : double.tryParse(_price.text.trim().replaceAll(',', ''));

  bool get _willGoNegative {
    if (_type != 'utilized' || _currentStock == null) return false;
    final q = _qtyValue ?? 0;
    return q > _currentStock!;
  }

  Future<void> _chooseSite() async {
    final id = await pickOne(
      context,
      'Select construction site',
      [for (final s in _sites) MapEntry('${s['id']}', '${s['name']}')],
    );
    if (id != null) {
      setState(() {
        _siteId = id;
        _knownLocations = [];
      });
      _loadLocations();
      _loadCurrentStock();
    }
  }

  Future<void> _chooseItem() async {
    final id = await pickOne(
      context,
      'Select material',
      [for (final i in _items) MapEntry('${i['id']}', '${i['name']} (${i['unit']})')],
    );
    if (id != null) {
      setState(() => _itemId = id);
      _loadCurrentStock();
    }
  }

  Future<void> _addNewItem() async {
    final added = await Navigator.of(context).push<ItemMap>(
      MaterialPageRoute(builder: (_) => AddItemPage(existingItems: _items)),
    );
    if (added != null && mounted) {
      setState(() {
        _items.add(added);
        _itemId = '${added['id']}';
        _currentStock = 0;
      });
    }
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 1)),
    );
    if (d != null) setState(() => _date = d);
  }

  Future<void> _review() async {
    final qty = _qtyValue;
    if (_siteId == null) {
      setState(() => _error = 'Select a construction site.');
      return;
    }
    if (_itemId == null) {
      setState(() => _error = 'Select a material.');
      return;
    }
    if (qty == null || qty <= 0) {
      setState(() => _error = 'Enter a quantity greater than 0.');
      return;
    }

    setState(() => _error = null);
    final item = _item!;
    final unit = '${item['unit']}';
    final location = _location.text.trim();
    final typeLabel = _type == 'received' ? 'Received (IN)' : 'Utilized (OUT)';
    final projectedBalance = (_currentStock ?? 0) + (_type == 'received' ? qty : -qty);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: const Text('Confirm entry'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Site: ${_site!['name']}', style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            Text('$typeLabel: ${fmtNum(qty)} $unit of ${item['name']}'),
            if (_type == 'utilized' && location.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('Used at: $location'),
              ),
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('Date: ${showDate(_date)}'),
            ),
            if (projectedBalance < 0) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.warningSoft,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  'Warning: Site stock for ${item['name']} will become ${fmtNum(projectedBalance)} $unit (negative). Record a Received entry if stock arrived earlier.',
                  style: const TextStyle(color: AppColors.warning, fontSize: 13),
                ),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Edit'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Record entry'),
          ),
        ],
      ),
    );

    if (confirmed == true) await _save(qty, location);
  }

  Future<void> _save(double qty, String location) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final supplier = _supplier.text.trim();
      final note = _note.text.trim();
      await supabase.from('stock_entries').insert({
        'entry_date': dbDate(_date),
        'site_id': _siteId,
        'item_id': _itemId,
        'entry_type': _type,
        'quantity': qty,
        'location': (_type == 'utilized' && location.isNotEmpty) ? location : null,
        'price': _priceEnabled ? _rateValue : null,
        'supplier': (_type == 'received' && supplier.isNotEmpty) ? supplier : null,
        'note': note.isEmpty ? null : note,
      });

      if (_type == 'utilized' && location.isNotEmpty) {
        final exists = _knownLocations.any((l) => l.toLowerCase() == location.toLowerCase());
        if (!exists) {
          try {
            await supabase.from('locations').insert({'site_id': _siteId, 'name': location});
          } on PostgrestException catch (_) {}
        }
      }

      if (!mounted) return;
      Navigator.pop(context, true);
    } on PostgrestException catch (e) {
      setState(() => _error = "Couldn't save entry: ${e.message}");
    } catch (_) {
      setState(() => _error = "Couldn't save entry. Try again.");
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _qty.dispose();
    _location.dispose();
    _price.dispose();
    _supplier.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final item = _item;
    final unit = item == null ? null : '${item['unit']}';
    final qty = _qtyValue;
    final rate = _rateValue;

    return Scaffold(
      appBar: AppBar(title: const Text('Record Material Entry')),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              SelectField(
                label: 'Construction site',
                value: _site == null ? null : '${_site!['name']}',
                onTap: _chooseSite,
              ),
              const SizedBox(height: 16),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(
                    value: 'received',
                    label: Text('Received (IN)'),
                    icon: Icon(LucideIcons.arrowDownLeft, size: 18),
                  ),
                  ButtonSegment(
                    value: 'utilized',
                    label: Text('Utilized (OUT)'),
                    icon: Icon(LucideIcons.arrowUpRight, size: 18),
                  ),
                ],
                selected: {_type},
                onSelectionChanged: (s) => setState(() {
                  _type = s.first;
                  _error = null;
                }),
              ),
              const SizedBox(height: 16),
              SelectField(
                label: 'Material',
                value: item == null ? null : '${item['name']} ($unit)',
                onTap: _chooseItem,
              ),
              if (_currentStock != null && unit != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6, left: 4),
                  child: Text(
                    'Current site stock: ${fmtNum(_currentStock)} $unit',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: _currentStock! < 0 ? AppColors.warning : AppColors.brand,
                    ),
                  ),
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _addNewItem,
                  icon: const Icon(LucideIcons.plusCircle, size: 16),
                  label: const Text('Add new material to list'),
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _qty,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setState(() => _error = null),
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                decoration: InputDecoration(
                  labelText: 'Quantity',
                  suffixText: unit,
                ),
              ),
              if (_willGoNegative && unit != null) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.warningSoft,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      const Icon(LucideIcons.alertTriangle, size: 16, color: AppColors.warning),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Quantity exceeds current stock (${fmtNum(_currentStock)} $unit). Balance will go negative.',
                          style: const TextStyle(color: AppColors.warning, fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
              SelectField(
                label: 'Entry date',
                value: showDate(_date),
                icon: LucideIcons.calendar,
                onTap: _pickDate,
              ),
              if (_type == 'utilized') ...[
                const SizedBox(height: 16),
                TextField(
                  controller: _location,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Where used? (e.g. 4th floor, boundary wall)',
                    prefixIcon: Icon(LucideIcons.mapPin, size: 18),
                  ),
                ),
                if (_knownLocations.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        for (final l in _knownLocations)
                          ActionChip(
                            label: Text(l),
                            onPressed: () => setState(() => _location.text = l),
                          ),
                      ],
                    ),
                  ),
              ],
              if (_type == 'received') ...[
                const SizedBox(height: 16),
                TextField(
                  controller: _supplier,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Supplier name (optional)',
                    prefixIcon: Icon(LucideIcons.truck, size: 18),
                  ),
                ),
              ],
              if (_priceEnabled) ...[
                const SizedBox(height: 16),
                TextField(
                  controller: _price,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: 'Rate per unit (optional)',
                    prefixText: 'Rs ',
                    helperText: (qty != null && qty > 0 && rate != null)
                        ? 'Total: Rs ${fmtNum(qty * rate)}'
                        : 'Leave blank if price is not entered',
                  ),
                ),
              ],
              const SizedBox(height: 16),
              TextField(
                controller: _note,
                decoration: const InputDecoration(
                  labelText: 'Note (e.g. Opening balance)',
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.dangerSoft,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    _error!,
                    style: const TextStyle(color: AppColors.danger, fontSize: 13),
                  ),
                ),
              ],
              const SizedBox(height: 24),
              ElevatedButton(
                onPressed: _saving ? null : _review,
                child: _saving
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Text('Review entry'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
