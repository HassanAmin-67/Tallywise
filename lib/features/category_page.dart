import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme.dart';
import '../data/database.dart';
import '../providers.dart';
import 'common.dart';

/// Returns the saved category's id, or null if nothing was saved.
Future<int?> openCategoryPage(BuildContext context, CategoryKind kind, {Category? category}) =>
    Navigator.push<int>(
      context,
      MaterialPageRoute(
        builder: (_) => CategoryPage(kind: kind, category: category),
      ),
    );

class CategoryPage extends ConsumerStatefulWidget {
  const CategoryPage({super.key, required this.kind, this.category});
  final CategoryKind kind;
  final Category? category;

  @override
  ConsumerState<CategoryPage> createState() => _CategoryPageState();
}

class _CategoryPageState extends ConsumerState<CategoryPage> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.category?.name);
  late String _icon = widget.category?.icon ?? 'more';
  late int _color = widget.category?.color ?? categoryColors.first;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  String? _validateName(String? text) {
    final name = text!.trim().toLowerCase();
    if (name.isEmpty) return 'Enter a name';
    final taken = (ref.read(categoriesProvider).value ?? const <Category>[]).where(
      (c) => c.kind == widget.kind && c.id != widget.category?.id && c.name.toLowerCase() == name,
    );
    if (taken.isEmpty) return null;
    return taken.first.archived
        ? 'You have an archived category with this name. Restore it in More.'
        : 'You already have this category';
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final id = await ref
          .read(dbProvider)
          .saveCategory(
            id: widget.category?.id,
            name: _name.text,
            kind: widget.kind,
            icon: _icon,
            color: _color,
          );
      if (mounted) Navigator.pop(context, id);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showMessage(context, 'Could not save: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          '${widget.category == null ? 'New' : 'Edit'} '
          '${widget.kind == CategoryKind.income ? 'income' : 'expense'} category',
        ),
      ),
      body: SafeArea(
        child: Form(
          key: _form,
          child: FormBody(
            children: [
              TextFormField(
                controller: _name,
                autofocus: widget.category == null,
                maxLength: 40,
                textCapitalization: TextCapitalization.sentences,
                autovalidateMode: AutovalidateMode.onUserInteractionIfError,
                decoration: const InputDecoration(labelText: 'Name', counterText: ''),
                validator: _validateName,
              ),
              const SizedBox(height: 16),
              Text('Color', style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 8),
              Wrap(
                children: [
                  for (final (i, c) in categoryColors.indexed)
                    IconButton(
                      tooltip: 'Color ${i + 1}',
                      isSelected: c == _color,
                      onPressed: () => setState(() => _color = c),
                      icon: CircleAvatar(
                        radius: 16,
                        backgroundColor: Color(c),
                        child: c == _color ? const Icon(Icons.check, color: Colors.white) : null,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              Text('Icon', style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 8),
              Wrap(
                children: [
                  for (final key in categoryIconKeys)
                    IconButton(
                      tooltip: key,
                      isSelected: key == _icon,
                      style: key == _icon
                          ? IconButton.styleFrom(
                              backgroundColor: scheme.primaryContainer,
                              foregroundColor: scheme.onPrimaryContainer,
                            )
                          : null,
                      onPressed: () => setState(() => _icon = key),
                      icon: Icon(categoryIcon(key)),
                    ),
                ],
              ),
              const SizedBox(height: 24),
              FilledButton(onPressed: _saving ? null : _save, child: const Text('Save')),
            ],
          ),
        ),
      ),
    );
  }
}

void openCategoriesPage(BuildContext context, CategoryKind kind) => Navigator.push(
  context,
  MaterialPageRoute<void>(builder: (_) => CategoriesPage(initialKind: kind)),
);

/// All categories, reached from More and from the entry form.
class CategoriesPage extends ConsumerWidget {
  const CategoriesPage({super.key, this.initialKind = CategoryKind.expense});
  final CategoryKind initialKind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(categoriesProvider).value ?? const <Category>[];
    return DefaultTabController(
      length: 2,
      initialIndex: initialKind.index,
      child: Builder(
        builder: (context) => Scaffold(
          appBar: AppBar(
            title: const Text('Categories'),
            bottom: const TabBar(
              tabs: [
                Tab(text: 'Expense'),
                Tab(text: 'Income'),
              ],
            ),
          ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () => openCategoryPage(
              context,
              CategoryKind.values[DefaultTabController.of(context).index],
            ),
            icon: const Icon(Icons.add),
            label: const Text('New category'),
          ),
          body: TabBarView(
            children: [
              for (final kind in CategoryKind.values)
                _CategoryList([
                  for (final c in all)
                    if (c.kind == kind) c,
                ]),
            ],
          ),
        ),
      ),
    );
  }
}

class _CategoryList extends ConsumerWidget {
  const _CategoryList(this.categories);
  final List<Category> categories;

  Future<void> _remove(BuildContext context, WidgetRef ref, Category c) async {
    final result = await ref.read(dbProvider).removeCategory(c);
    if (!context.mounted) return;
    showMessage(context, switch (result) {
      RemoveResult.deleted => '${c.name} deleted',
      RemoveResult.archived => '${c.name} archived. Its past transactions are kept.',
      RemoveResult.repeats => 'A repeating entry uses ${c.name}. Change that first.',
      _ => 'Keep at least one category',
    });
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final archived = categories.where((c) => c.archived);
    return ListView(
      padding: const EdgeInsets.only(bottom: 96),
      children: [
        for (final c in categories.where((c) => !c.archived))
          ListTile(
            leading: CategoryAvatar(c),
            title: Text(c.name),
            onTap: () => openCategoryPage(context, c.kind, category: c),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: 'Edit ${c.name}',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => openCategoryPage(context, c.kind, category: c),
                ),
                IconButton(
                  tooltip: 'Remove ${c.name}',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => _remove(context, ref, c),
                ),
              ],
            ),
          ),
        if (archived.isNotEmpty) const ListTile(title: Text('Archived')),
        for (final c in archived)
          ListTile(
            leading: Opacity(opacity: .5, child: CategoryAvatar(c)),
            title: Text(c.name),
            trailing: TextButton(
              onPressed: () => ref.read(dbProvider).setCategoryArchived(c.id, false),
              child: const Text('Restore'),
            ),
          ),
      ],
    );
  }
}
