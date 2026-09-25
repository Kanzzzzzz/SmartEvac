import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../data/models/family_plan.dart';
import '../../state/preparedness_provider.dart';
import '../../theme/tokens.dart';
import '../../widgets/page_scroll.dart';
import '../../widgets/toast.dart';

class _ContactFields {
  _ContactFields([EmergencyContact contact = const EmergencyContact()])
      : name = TextEditingController(text: contact.name),
        phone = TextEditingController(text: contact.phone);

  final TextEditingController name;
  final TextEditingController phone;

  EmergencyContact get value =>
      EmergencyContact(name: name.text.trim(), phone: phone.text.trim());

  bool get isEmpty => name.text.trim().isEmpty && phone.text.trim().isEmpty;

  void dispose() {
    name.dispose();
    phone.dispose();
  }
}

/// The household's emergency plan: where to meet, who to reach and any medical
/// notes. Everything is saved on this phone as you type, so there is no Save
/// button to forget.
class FamilyPlanScreen extends StatefulWidget {
  const FamilyPlanScreen({super.key});

  @override
  State<FamilyPlanScreen> createState() => _FamilyPlanScreenState();
}

class _FamilyPlanScreenState extends State<FamilyPlanScreen> {
  late final PreparednessProvider _prep;
  late final TextEditingController _place;
  late final TextEditingController _notes;
  final List<_ContactFields> _contacts = [];
  Timer? _saveTimer;

  @override
  void initState() {
    super.initState();
    _prep = context.read<PreparednessProvider>();
    final plan = _prep.plan;
    _place = TextEditingController(text: plan.meetingPlace)
      ..addListener(_scheduleSave);
    _notes = TextEditingController(text: plan.medicalNotes)
      ..addListener(_scheduleSave);
    for (final c in plan.contacts) {
      _contacts.add(_watch(_ContactFields(c)));
    }
    if (_contacts.isEmpty) _contacts.add(_watch(_ContactFields()));
  }

  _ContactFields _watch(_ContactFields fields) {
    fields.name.addListener(_scheduleSave);
    fields.phone.addListener(_scheduleSave);
    return fields;
  }

  @override
  void dispose() {
    // Save what was typed in the last moments before leaving.
    if (_saveTimer?.isActive ?? false) {
      _saveTimer!.cancel();
      _save();
    }
    _place.dispose();
    _notes.dispose();
    for (final c in _contacts) {
      c.dispose();
    }
    super.dispose();
  }

  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 500), _save);
  }

  void _save() {
    _prep.savePlan(FamilyPlan(
      meetingPlace: _place.text.trim(),
      medicalNotes: _notes.text.trim(),
      contacts: [
        for (final c in _contacts)
          if (!c.isEmpty) c.value,
      ],
    ));
  }

  void _addContact() {
    setState(() => _contacts.add(_watch(_ContactFields())));
  }

  void _removeContact(int index) {
    final removed = _contacts[index];
    final saved = removed.value;
    setState(() => _contacts.removeAt(index));
    removed.dispose();
    _save();
    showAppSnack(
      context,
      'Removed ${saved.name.isEmpty ? 'contact' : saved.name}',
      actionLabel: 'Undo',
      onAction: () {
        if (!mounted) return;
        setState(() =>
            _contacts.insert(index.clamp(0, _contacts.length), _watch(_ContactFields(saved))));
        _save();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Family plan')),
      body: PageScroll(
        padding: const EdgeInsets.fromLTRB(
            Space.gutter, Space.sm, Space.gutter, Space.xxl),
        children: [
          Row(
            children: [
              Icon(Icons.lock_outline_rounded,
                  color: theme.colorScheme.onSurfaceVariant),
              const SizedBox(width: Space.sm),
              Expanded(
                child: Text(
                  'Saved only on this phone, as you type.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant),
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.xl),
          TextField(
            controller: _place,
            textInputAction: TextInputAction.next,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Where will we meet?',
              helperText: 'A place everyone knows, away from danger. '
                  'Example: Janiuay Plaza.',
              helperMaxLines: 2,
            ),
          ),
          const SizedBox(height: Space.xl),
          Semantics(
            header: true,
            child: Text('People to reach', style: theme.textTheme.titleMedium),
          ),
          const SizedBox(height: Space.md),
          for (final (i, c) in _contacts.indexed) ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(Space.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: c.name,
                      textInputAction: TextInputAction.next,
                      textCapitalization: TextCapitalization.words,
                      autofillHints: const [AutofillHints.name],
                      decoration: const InputDecoration(labelText: 'Name'),
                    ),
                    const SizedBox(height: Space.md),
                    TextField(
                      controller: c.phone,
                      keyboardType: TextInputType.phone,
                      textInputAction: TextInputAction.done,
                      autofillHints: const [AutofillHints.telephoneNumber],
                      decoration:
                          const InputDecoration(labelText: 'Phone number'),
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        onPressed: () => _removeContact(i),
                        icon: const Icon(Icons.delete_outline_rounded),
                        label: Text('Remove person ${i + 1}'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: Space.md),
          ],
          OutlinedButton.icon(
            onPressed: _addContact,
            icon: const Icon(Icons.person_add_alt_1_rounded),
            label: const Text('Add a person'),
          ),
          const SizedBox(height: Space.xl),
          TextField(
            controller: _notes,
            minLines: 3,
            maxLines: 6,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Medical notes',
              helperText: 'Allergies, conditions or medicine someone in the '
                  'household needs.',
              helperMaxLines: 2,
              alignLabelWithHint: true,
            ),
          ),
        ],
      ),
    );
  }
}
