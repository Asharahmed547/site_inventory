import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'theme.dart';

class AddItemPage extends StatefulWidget {
  final List<ItemMap> existingItems;
  const AddItemPage({super.key, required this.existingItems});

  @override
  State<AddItemPage> createState() => _AddItemPageState();
}

class _AddItemPageState extends State<AddItemPage> {
  final _name = TextEditingController();
  final _customUnit = TextEditingController();
  final _customCategory = TextEditingController();
  final _details = TextEditingController();
  String? _unit;
  String? _category;
  bool _saving = false;
  String? _error;

  static const _starterUnits = [
    'bag',
    'ton',
    'piece',
    'roll',
    'feet',
    'kg',
    'trolley',
    'liter',
  ];
  static const _starterCategories = [
    'Structure',
    'Finishing',
    'Electrical',
    'Plumbing',
    'Fuel',
  ];

  List<String> get _units {
    final set = <String>{..._starterUnits};
    for (final i in widget.existingItems) {
      final u = '${i['unit'] ?? ''}'.trim();
      if (u.isNotEmpty) set.add(u);
    }
    return set.toList();
  }

  List<String> get _categories {
    final set = <String>{..._starterCategories};
    for (final i in widget.existingItems) {
      final c = '${i['category'] ?? ''}'.trim();
      if (c.isNotEmpty) set.add(c);
    }
    return set.toList();
  }

  List<String> get _similarItems {
    final q = _name.text.trim().toLowerCase();
    if (q.length < 2) return const [];
    return [
      for (final i in widget.existingItems)
        if ('${i['name']}'.toLowerCase().contains(q) ||
            q.contains('${i['name']}'.toLowerCase()))
          '${i['name']} (${i['unit']})',
    ];
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    final unit = _customUnit.text.trim().isNotEmpty ? _customUnit.text.trim() : (_unit ?? '');
    final cat = _customCategory.text.trim().isNotEmpty
        ? _customCategory.text.trim()
        : (_category ?? '');

    if (name.isEmpty) {
      setState(() => _error = 'Enter a material name.');
      return;
    }
    if (unit.isEmpty) {
      setState(() => _error = 'Select or type a unit.');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final detailsText = _details.text.trim();
      final row = await supabase
          .from('items')
          .insert({
            'name': name,
            'unit': unit,
            'category': cat.isEmpty ? null : cat,
            if (detailsText.isNotEmpty) 'extra_details': {'notes': detailsText},
          })
          .select()
          .single();
      if (!mounted) return;
      Navigator.pop(context, row);
    } on PostgrestException catch (e) {
      setState(() {
        _error = e.code == '23505'
            ? '"$name" is already in your materials list.'
            : "Couldn't save material: ${e.message}";
      });
    } catch (_) {
      setState(() => _error = "Couldn't save material. Try again.");
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _customUnit.dispose();
    _customCategory.dispose();
    _details.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final similar = _similarItems;
    return Scaffold(
      appBar: AppBar(title: const Text('Add Material')),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              TextField(
                controller: _name,
                autofocus: true,
                textCapitalization: TextCapitalization.words,
                onChanged: (_) => setState(() => _error = null),
                decoration: const InputDecoration(
                  labelText: 'Material name (e.g. OPC Cement, Steel 40 Grade)',
                ),
              ),
              if (similar.isNotEmpty) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(12),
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
                          'Similar items already exist: ${similar.join(', ')}',
                          style: const TextStyle(color: AppColors.warning, fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 20),
              Text('Unit (cannot be changed after entries exist)',
                  style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final u in _units)
                    ChoiceChip(
                      label: Text(u),
                      selected: _customUnit.text.trim().isEmpty && _unit == u,
                      onSelected: (_) => setState(() {
                        _unit = u;
                        _customUnit.clear();
                        _error = null;
                      }),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _customUnit,
                onChanged: (_) => setState(() {
                  if (_customUnit.text.trim().isNotEmpty) _unit = null;
                  _error = null;
                }),
                decoration: const InputDecoration(
                  labelText: 'Or type a custom unit (e.g. bundle, drum)',
                ),
              ),
              const SizedBox(height: 20),
              Text('Category (optional)', style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final c in _categories)
                    ChoiceChip(
                      label: Text(c),
                      selected: _customCategory.text.trim().isEmpty && _category == c,
                      onSelected: (sel) => setState(() {
                        _category = sel ? c : null;
                        _customCategory.clear();
                      }),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _customCategory,
                textCapitalization: TextCapitalization.words,
                onChanged: (_) => setState(() {
                  if (_customCategory.text.trim().isNotEmpty) _category = null;
                }),
                decoration: const InputDecoration(
                  labelText: 'Or type a custom category',
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _details,
                decoration: const InputDecoration(
                  labelText: 'Brand, size, or grade (optional)',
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
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Text('Add material'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
