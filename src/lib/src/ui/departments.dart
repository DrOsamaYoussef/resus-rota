import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../model/model.dart';
import '../store/store.dart';
import 'setup.dart';
import 'widgets.dart';

/// The departments this device holds, and the way to a second one (item 74).
///
/// The store has held a collection of departments for a while - a department is
/// keyed by its id, a month by its department and its month - but nothing on a
/// screen could make a second one, see the list, or switch. A head of a second
/// department, or anyone wanting to try the app without writing his name and
/// his reason on a real department's month, had one department and no way past
/// it.
///
/// This is that way, and it is deliberately plain: one list, one switch, one
/// new department, one delete. Rule 76 is what it enforces - a new department
/// starts empty and is asked its own questions, and nothing crosses between
/// two departments.
class DepartmentsPage extends StatelessWidget {
  const DepartmentsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final l = L10n.of(context);
    final p = paletteOf(context);
    final departments = store.departments;
    final activeId = store.activeDepartment?.id;

    return Scaffold(
      appBar: titledBar(context, title: l.t('departments'), actions: [
        IconButton(
          key: const Key('new-department'),
          tooltip: l.t('newDepartment'),
          icon: const Icon(Icons.add),
          onPressed: () => _create(context, store),
        ),
      ]),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 28),
        children: [
          for (final department in departments)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _DepartmentCard(
                department: department,
                active: department.id == activeId,
                canDelete: departments.length > 1,
              ),
            ),
          if (departments.isEmpty)
            Text(l.t('departmentsEmpty'),
                style: Theme.of(context)
                    .textTheme
                    .bodyMedium
                    ?.copyWith(color: p.muted)),
          const SizedBox(height: 6),
          Text(
            l.t('departmentsHint'),
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: p.muted, height: 1.4),
          ),
        ],
      ),
    );
  }

  /// A new department: a name, and whether it is a test one.
  ///
  /// The wizard opens on it straight away, because rule 64 and rule 76 ask a
  /// new department its own questions and nothing can be built until it has
  /// answered them. The list page is replaced rather than stacked, so the back
  /// arrow from the wizard returns to where the head came from and not to a
  /// list he did not ask to see.
  Future<void> _create(BuildContext context, AppStore store) async {
    final made = await showDialog<_NewDepartment>(
      context: context,
      builder: (_) => const _NewDepartmentDialog(),
    );
    if (made == null || !context.mounted) return;
    await store.createDepartment(name: made.name, test: made.test);
    if (!context.mounted) return;
    await Navigator.of(context).pushReplacement(MaterialPageRoute(
      builder: (_) => const GuidedSetupPage(),
    ));
  }
}

class _NewDepartment {
  final String name;
  final bool test;
  const _NewDepartment(this.name, this.test);
}

/// What a new department is told about itself: its name, and whether it exists
/// to be tried in.
class _NewDepartmentDialog extends StatefulWidget {
  const _NewDepartmentDialog();

  @override
  State<_NewDepartmentDialog> createState() => _NewDepartmentDialogState();
}

class _NewDepartmentDialogState extends State<_NewDepartmentDialog> {
  final _name = TextEditingController();
  bool _test = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    return AlertDialog(
      title: Text(l.t('newDepartmentTitle')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              key: const Key('department-name'),
              controller: _name,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: l.t('departmentName'),
                hintText: l.t('departmentNameHint'),
              ),
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              key: const Key('test-department'),
              contentPadding: EdgeInsets.zero,
              value: _test,
              onChanged: (v) => setState(() => _test = v),
              title: Text(l.t('testDepartment')),
              subtitle: Text(l.t('testDepartmentHint'),
                  style: Theme.of(context).textTheme.bodySmall),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l.t('cancel')),
        ),
        FilledButton(
          key: const Key('create-department'),
          onPressed: () => Navigator.of(context)
              .pop(_NewDepartment(_name.text.trim(), _test)),
          child: Text(l.t('create')),
        ),
      ],
    );
  }
}

/// One department in the list: what it is, whether it is the one in use, and
/// the one thing that can be done to it.
class _DepartmentCard extends StatelessWidget {
  final DepartmentConfig department;
  final bool active;
  final bool canDelete;

  const _DepartmentCard({
    required this.department,
    required this.active,
    required this.canDelete,
  });

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final l = L10n.of(context);
    final p = paletteOf(context);
    final name = department.name.trim().isEmpty
        ? l.t('untitledDepartment')
        : department.name.trim();
    final details = <String>[
      if (department.hospital.trim().isNotEmpty) department.hospital.trim(),
      l.count('doctor', department.doctors.length),
    ];

    return Card(
      child: InkWell(
        key: Key('department-${department.id}'),
        onTap: () async {
          if (!active) await store.setActiveDepartment(department.id);
          if (!context.mounted) return;
          Navigator.of(context).pop();
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            name,
                            style: Theme.of(context).textTheme.titleMedium,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (department.isTest) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: p.muted.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(l.t('testBadge'),
                                style: Theme.of(context)
                                    .textTheme
                                    .labelSmall
                                    ?.copyWith(color: p.muted)),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      details.join('  ·  '),
                      style: Theme.of(context)
                          .textTheme
                          .bodySmall
                          ?.copyWith(color: p.muted),
                    ),
                  ],
                ),
              ),
              if (active)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Icon(Icons.check_circle, size: 20, color: p.accent),
                ),
              if (canDelete)
                IconButton(
                  key: Key('delete-department-${department.id}'),
                  tooltip: l.t('deleteDepartment'),
                  icon: const Icon(Icons.delete_outline, size: 20),
                  onPressed: () => _delete(context, store, name),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Deleting is the one action here that loses work, so it names the
  /// department and what goes with it before it happens.
  Future<void> _delete(
      BuildContext context, AppStore store, String name) async {
    final l = L10n.of(context);
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l.t('deleteDepartment')),
        content: Text(l.t('deleteDepartmentBody').replaceAll('{name}', name)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l.t('cancel')),
          ),
          FilledButton(
            key: const Key('confirm-delete-department'),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l.t('delete')),
          ),
        ],
      ),
    );
    if (sure != true) return;
    final done = await store.deleteDepartment(department.id);
    if (!context.mounted) return;
    if (!done) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l.t('cannotDeleteLastDepartment'))));
    }
  }
}
