import 'package:flutter/material.dart';
import 'models.dart';

class SlotDialog extends StatefulWidget {
  final List<Subject> subjects;
  final SlotData? existing;
  final String slotLabel;

  const SlotDialog({
    super.key,
    required this.subjects,
    required this.slotLabel,
    this.existing,
  });

  @override
  State<SlotDialog> createState() => _SlotDialogState();
}

class _SlotDialogState extends State<SlotDialog> {
  String? selectedSubjectId;
  late TextEditingController teacherCtrl;
  late TextEditingController noteCtrl;

  @override
  void initState() {
    super.initState();
    selectedSubjectId = widget.existing?.subjectId;
    teacherCtrl = TextEditingController(text: widget.existing?.teacherOverride ?? '');
    noteCtrl = TextEditingController(text: widget.existing?.note ?? '');
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.slotLabel),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<String>(
              value: selectedSubjectId,
              decoration: const InputDecoration(labelText: 'Subject'),
              hint: const Text('— Empty —'),
              items: [
                const DropdownMenuItem(value: null, child: Text('— Empty —')),
                ...widget.subjects.map((s) => DropdownMenuItem(
                      value: s.id,
                      child: Row(children: [
                        Container(width: 12, height: 12, decoration: BoxDecoration(color: Color(s.color), shape: BoxShape.circle)),
                        const SizedBox(width: 8),
                        Text(s.name),
                      ]),
                    )),
              ],
              onChanged: (v) => setState(() => selectedSubjectId = v),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: teacherCtrl,
              decoration: const InputDecoration(labelText: 'Teacher Override', hintText: 'Leave blank for default'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: noteCtrl,
              decoration: const InputDecoration(labelText: 'Note', hintText: 'e.g. Room 101, Lab'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: () {
            if (selectedSubjectId == null) {
              Navigator.pop(context, null);
            } else {
              Navigator.pop(context, SlotData(
                subjectId: selectedSubjectId!,
                teacherOverride: teacherCtrl.text.trim(),
                note: noteCtrl.text.trim(),
              ));
            }
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}