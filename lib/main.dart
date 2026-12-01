import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'theme.dart';
import 'router.dart';
import 'add_entry_page.dart';
import 'add_item_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(url: supabaseUrl, anonKey: supabaseKey);
  runApp(const MemonSiteApp());
}

class MemonSiteApp extends StatelessWidget {
  const MemonSiteApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'Memon Real Estate — Site Inventory',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: ThemeMode.system,
      routerConfig: appRouter,
    );
  }
}

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  late Future<ItemMap> _future;
  String _search = '';
  String? _siteFilter;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<ItemMap> _load() async {
    final uid = supabase.auth.currentUser!.id;
    final profile =
        await supabase.from('profiles').select().eq('id', uid).maybeSingle();
    final sites = await supabase.from('sites').select().order('name');
    final items = await supabase.from('items').select().order('name');
    final balance =
        await supabase.from('stock_balance').select().order('item_name');
    return {
      'profile': profile,
      'sites': sites,
      'items': items,
      'balance': balance,
    };
  }

  void _reload() => setState(() => _future = _load());

  Future<void> _openRecordEntry(List<ItemMap> sites, List<ItemMap> items) async {
    final activeSites = sites.where((s) => s['status'] == 'active').toList();
    if (activeSites.isEmpty || items.isEmpty) {
      snack(context, 'Add at least one active site and one material first.', isError: true);
      return;
    }
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => AddEntryPage(sites: sites, items: items)),
    );
    if (saved == true && mounted) {
      snack(context, 'Stock entry recorded');
      _reload();
    }
  }

  Future<void> _openAddItem(List<ItemMap> items) async {
    final added = await Navigator.of(context).push<ItemMap>(
      MaterialPageRoute(builder: (_) => AddItemPage(existingItems: items)),
    );
    if (added != null && mounted) {
      snack(context, '${added['name']} added');
      _reload();
    }
  }

  Future<void> _openAddSiteDialog() async {
    final nameCtrl = TextEditingController();
    final locCtrl = TextEditingController();
    final formKey = GlobalKey<FormState>();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: const Text('Add construction site'),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: nameCtrl,
                autofocus: true,
                textCapitalization: TextCapitalization.words,
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Site name is required' : null,
                decoration: const InputDecoration(
                  labelText: 'Site name (e.g. Bridge Vista)',
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: locCtrl,
                decoration: const InputDecoration(
                  labelText: 'Area or block (optional)',
                ),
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
            onPressed: () {
              if (formKey.currentState!.validate()) Navigator.pop(ctx, true);
            },
            child: const Text('Add site'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;
    try {
      await supabase.from('sites').insert({
        'name': nameCtrl.text.trim(),
        'location': locCtrl.text.trim().isEmpty ? null : locCtrl.text.trim(),
      });
      if (mounted) {
        snack(context, 'Site "${nameCtrl.text.trim()}" added');
        _reload();
      }
    } on PostgrestException catch (e) {
      if (mounted) {
        snack(
          context,
          e.code == '23505' ? 'A site with this name already exists.' : "Couldn't save site.",
          isError: true,
        );
      }
    }
  }

  Future<void> _toggleSiteStatus(ItemMap site) async {
    final nextStatus = site['status'] == 'active' ? 'completed' : 'active';
    try {
      await supabase.from('sites').update({'status': nextStatus}).eq('id', site['id']);
      if (mounted) {
        snack(context, 'Site marked $nextStatus');
        _reload();
      }
    } catch (_) {
      if (mounted) snack(context, "Couldn't update site status.", isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<ItemMap>(
      future: _future,
      builder: (context, snap) {
        final loaded = snap.connectionState == ConnectionState.done && !snap.hasError;
        final data = loaded ? snap.data! : null;
        final profile = data?['profile'] as ItemMap?;
        final sites = data == null ? <ItemMap>[] : List<ItemMap>.from(data['sites'] as List);
        final items = data == null ? <ItemMap>[] : List<ItemMap>.from(data['items'] as List);
        final balance = data == null ? <ItemMap>[] : List<ItemMap>.from(data['balance'] as List);

        return Scaffold(
          appBar: AppBar(
            title: const Text('Site Inventory'),
            actions: [
              if (loaded)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ElevatedButton.icon(
                    onPressed: () => _openRecordEntry(sites, items),
                    icon: const Icon(LucideIcons.plus, size: 18),
                    label: const Text('Record entry'),
                  ),
                ),
              IconButton(
                tooltip: 'Refresh',
                icon: const Icon(LucideIcons.refreshCw, size: 18),
                onPressed: _reload,
              ),
              const SizedBox(width: 8),
            ],
          ),
          body: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: AppSpacing.maxContentWidth),
              child: Builder(
                builder: (context) {
                  if (!loaded && snap.connectionState != ConnectionState.done) {
                    return const Padding(
                      padding: EdgeInsets.all(16),
                      child: SkeletonList(count: 5),
                    );
                  }
                  if (snap.hasError) {
                    return Padding(
                      padding: const EdgeInsets.all(16),
                      child: EmptyStateView(
                        icon: LucideIcons.wifiOff,
                        title: "Couldn't load site inventory",
                        subtitle: 'Check your internet connection and try again.',
                        actionLabel: 'Retry',
                        onAction: _reload,
                      ),
                    );
                  }
                  if (profile == null || profile['is_active'] == false) {
                    return Padding(
                      padding: const EdgeInsets.all(16),
                      child: EmptyStateView(
                        icon: LucideIcons.userX,
                        title: 'Account inactive',
                        subtitle: 'Ask the Owner to activate your profile.',
                        actionLabel: 'Sign out',
                        onAction: () async {
                          await supabase.auth.signOut();
                          if (context.mounted) context.go('/login');
                        },
                      ),
                    );
                  }

                  final activeSites = sites.where((s) => s['status'] == 'active').toList();
                  final negativeCount = balance.where((b) {
                    final val = (b['balance'] as num?)?.toDouble() ?? 0;
                    return val < 0;
                  }).length;

                  return LayoutBuilder(
                    builder: (context, box) {
                      final wide = box.maxWidth >= 820;
                      final stockColumn = _buildStockBalanceColumn(sites, balance);
                      final sitesItemsColumn = _buildSitesAndMaterialsColumn(sites, items);

                      return ListView(
                        padding: const EdgeInsets.all(16),
                        children: [
                          Row(
                            children: [
                              _MetricTile(
                                label: 'Active sites',
                                value: '${activeSites.length}',
                                icon: LucideIcons.building2,
                              ),
                              const SizedBox(width: 12),
                              _MetricTile(
                                label: 'Materials',
                                value: '${items.length}',
                                icon: LucideIcons.package,
                              ),
                              if (negativeCount > 0) ...[
                                const SizedBox(width: 12),
                                _MetricTile(
                                  label: 'Negative stock',
                                  value: '$negativeCount',
                                  icon: LucideIcons.alertTriangle,
                                  accent: AppColors.warning,
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 20),

                          if (wide)
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(flex: 3, child: stockColumn),
                                const SizedBox(width: 20),
                                Expanded(flex: 2, child: sitesItemsColumn),
                              ],
                            )
                          else ...[
                            stockColumn,
                            const SizedBox(height: 24),
                            sitesItemsColumn,
                          ],
                        ],
                      );
                    },
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildStockBalanceColumn(List<ItemMap> sites, List<ItemMap> balance) {
    final siteNames = {for (final s in sites) '${s['id']}': '${s['name']}'};
    final filtered = balance.where((b) {
      final matchSite = _siteFilter == null || '${b['site_id']}' == _siteFilter;
      final matchQuery = _search.isEmpty ||
          '${b['item_name']}'.toLowerCase().contains(_search.toLowerCase());
      return matchSite && matchQuery;
    }).toList();

    final grouped = <String, List<ItemMap>>{};
    for (final b in filtered) {
      grouped.putIfAbsent('${b['site_id']}', () => []).add(b);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Live site stock', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 10),
        TextField(
          onChanged: (v) => setState(() => _search = v),
          decoration: InputDecoration(
            hintText: 'Filter materials (Cement, Steel, Blocks)...',
            prefixIcon: const Icon(LucideIcons.search, size: 18),
            suffixIcon: _search.isNotEmpty
                ? IconButton(
                    icon: const Icon(LucideIcons.x, size: 16),
                    onPressed: () => setState(() => _search = ''),
                  )
                : null,
          ),
        ),
        if (sites.length > 1) ...[
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                ChoiceChip(
                  label: const Text('All sites'),
                  selected: _siteFilter == null,
                  onSelected: (_) => setState(() => _siteFilter = null),
                ),
                const SizedBox(width: 8),
                for (final s in sites)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text('${s['name']}'),
                      selected: _siteFilter == '${s['id']}',
                      onSelected: (_) => setState(() => _siteFilter = '${s['id']}'),
                    ),
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        if (grouped.isEmpty)
          EmptyStateView(
            icon: LucideIcons.packageOpen,
            title: _search.isNotEmpty ? 'No matching material' : 'No stock entries yet',
            subtitle: _search.isNotEmpty
                ? 'Clear your search filter to view all materials.'
                : 'Tap "Record entry" to log received or utilized materials.',
          )
        else
          for (final entry in grouped.entries)
            Card(
              margin: const EdgeInsets.only(bottom: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
                    child: Row(
                      children: [
                        const Icon(LucideIcons.mapPin, size: 16, color: AppColors.brand),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            siteNames[entry.key] ?? 'Construction Site',
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                        ),
                        Text(
                          '${entry.value.length} items',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  const Divider(),
                  for (int i = 0; i < entry.value.length; i++) ...[
                    if (i > 0) const Divider(),
                    _StockBalanceRow(row: entry.value[i]),
                  ],
                ],
              ),
            ),
      ],
    );
  }

  Widget _buildSitesAndMaterialsColumn(List<ItemMap> sites, List<ItemMap> items) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text('Sites (${sites.length})',
                  style: Theme.of(context).textTheme.titleMedium),
            ),
            OutlinedButton.icon(
              onPressed: _openAddSiteDialog,
              icon: const Icon(LucideIcons.plus, size: 16),
              label: const Text('Add site'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (sites.isEmpty)
          const EmptyStateView(
            icon: LucideIcons.building,
            title: 'No sites added',
            subtitle: 'Add your first construction site to start tracking material.',
          )
        else
          Card(
            child: Column(
              children: [
                for (int i = 0; i < sites.length; i++) ...[
                  if (i > 0) const Divider(),
                  ListTile(
                    title: Text(
                      '${sites[i]['name']}',
                      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
                    ),
                    subtitle: Text(
                      sites[i]['location'] == null
                          ? '${sites[i]['status']}'.toUpperCase()
                          : '${sites[i]['location']} · ${'${sites[i]['status']}'.toUpperCase()}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    trailing: Switch(
                      value: sites[i]['status'] == 'active',
                      onChanged: (_) => _toggleSiteStatus(sites[i]),
                    ),
                  ),
                ],
              ],
            ),
          ),
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(
              child: Text('Materials (${items.length})',
                  style: Theme.of(context).textTheme.titleMedium),
            ),
            OutlinedButton.icon(
              onPressed: () => _openAddItem(items),
              icon: const Icon(LucideIcons.plus, size: 16),
              label: const Text('Add material'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (items.isEmpty)
          const EmptyStateView(
            icon: LucideIcons.package,
            title: 'No materials yet',
            subtitle: 'Add Cement, Steel, Blocks, or any custom item.',
          )
        else
          Card(
            child: Column(
              children: [
                for (int i = 0; i < items.length; i++) ...[
                  if (i > 0) const Divider(),
                  ListTile(
                    dense: true,
                    title: Text(
                      '${items[i]['name']}',
                      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                    ),
                    subtitle: Text(
                      items[i]['category'] == null
                          ? 'Unit: ${items[i]['unit']}'
                          : 'Unit: ${items[i]['unit']} · ${items[i]['category']}',
                      style: Theme.of(context).textTheme.bodySmall,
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

class _MetricTile extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color accent;

  const _MetricTile({
    required this.label,
    required this.value,
    required this.icon,
    this.accent = AppColors.brand,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, size: 18, color: accent),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(value, style: Theme.of(context).textTheme.headlineSmall),
                  Text(label, style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StockBalanceRow extends StatelessWidget {
  final ItemMap row;
  const _StockBalanceRow({required this.row});

  @override
  Widget build(BuildContext context) {
    final bal = (row['balance'] as num?)?.toDouble() ?? 0;
    final isNegative = bal < 0;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${row['item_name']}',
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
                ),
                const SizedBox(height: 4),
                Text(
                  'In: ${fmtNum(row['total_received'])}   ·   Out: ${fmtNum(row['total_utilized'])}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: isNegative
                  ? AppColors.warningSoft
                  : AppColors.brand.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              '${fmtNum(bal)} ${row['unit']}',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 14,
                color: isNegative ? AppColors.warning : AppColors.brand,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
