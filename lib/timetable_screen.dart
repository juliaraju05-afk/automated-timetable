import 'package:flutter/material.dart';
import 'dart:math';
import 'models.dart';
import 'slot_dialog.dart';

// ── PERIOD MODEL ──────────────────────────────────────────────
class PeriodEntry {
  bool isBreak;
  int number;
  TimeOfDay start;
  TimeOfDay end;

  PeriodEntry({required this.isBreak, required this.number, required this.start, required this.end});

  String get label => '${_fmt(start)} – ${_fmt(end)}';
  String _fmt(TimeOfDay t) => '${t.hour.toString().padLeft(2,'0')}:${t.minute.toString().padLeft(2,'0')}';

  /// Duration in minutes (used by load calculator & syllabus tracker)
  int get durationMinutes {
    final s = start.hour * 60 + start.minute;
    final e = end.hour * 60 + end.minute;
    return (e - s).abs();
  }
}

// ── TIMETABLE MODEL ───────────────────────────────────────────
class TimetableModel {
  String id;
  String name;
  Map<String, SlotData> data;

  TimetableModel({required this.id, required this.name, Map<String, SlotData>? data})
      : data = data ?? {};
}

// ── SYLLABUS MODEL (NEW) ──────────────────────────────────────
class SyllabusEntry {
  String subjectId;
  int totalHours; // total hours for the entire syllabus

  SyllabusEntry({required this.subjectId, required this.totalHours});
}

// ── SCHEDULE ISSUE MODEL (NEW) ────────────────────────────────
enum IssueLevel { ok, warning, error }

class ScheduleIssue {
  final IssueLevel level;
  final String title;
  final String detail;
  ScheduleIssue({required this.level, required this.title, required this.detail});
}

class TimetableScreen extends StatefulWidget {
  const TimetableScreen({super.key});
  @override
  State<TimetableScreen> createState() => _TimetableScreenState();
}

class _TimetableScreenState extends State<TimetableScreen> with SingleTickerProviderStateMixin {
  // ── DAYS ──────────────────────────────────────────────────
  final List<String> allDays = ['Mon','Tue','Wed','Thu','Fri','Sat','Sun'];
  List<String> activeDays = ['Mon','Tue','Wed','Thu','Fri'];

  // ── TIMETABLES ────────────────────────────────────────────
  List<TimetableModel> timetables = [];
  int currentTimetableIndex = 0;

  TimetableModel get currentTimetable => timetables[currentTimetableIndex];
  Map<String, SlotData> get timetableData => currentTimetable.data;

  // ── SUBJECTS & PERIODS ────────────────────────────────────
  List<Subject> subjects = [];
  List<PeriodEntry> periods = [];

  TimeOfDay startTime = const TimeOfDay(hour: 8, minute: 0);
  TimeOfDay endTime   = const TimeOfDay(hour: 16, minute: 0);
  int periodDuration  = 60;
  int breakAfter      = 3;
  int breakDuration   = 15;

  final nameCtrl    = TextEditingController();
  final teacherCtrl = TextEditingController();
  Color pickedColor = const Color(0xFF6C63FF);

  // ── NEW: SYLLABUS & ANALYSIS STATE ───────────────────────
  List<SyllabusEntry> syllabusEntries = [];
  int maxHoursPerDay  = 8;
  int maxHoursPerWeek = 30;
  int semesterWeeks   = 16; // used to auto-calc h/week
  List<ScheduleIssue> _lastIssues = [];

  // ── NEW: TABBED SIDEBAR ───────────────────────────────────
  late TabController _sidebarTab;

  @override
  void initState() {
    super.initState();
    _sidebarTab = TabController(length: 4, vsync: this);
    subjects = [
      Subject(id:'1', name:'Mathematics', teacher:'Mr. Smith',  color:0xFF6C63FF),
      Subject(id:'2', name:'Science',     teacher:'Ms. Jones',  color:0xFF00BCD4),
      Subject(id:'3', name:'English',     teacher:'Mr. Blake',  color:0xFFE91E63),
      Subject(id:'4', name:'History',     teacher:'Ms. Lee',    color:0xFFFF9800),
      Subject(id:'5', name:'Physical Ed', teacher:'Mr. Ramos',  color:0xFF4CAF50),
    ];
    timetables = [TimetableModel(id:'1', name:'Class A')];
    buildPeriods();
    _initSyllabus();
  }

  @override
  void dispose() {
    _sidebarTab.dispose();
    super.dispose();
  }

  void _initSyllabus() {
    syllabusEntries = subjects.map((s) => SyllabusEntry(
      subjectId: s.id, totalHours: 64,
    )).toList();
  }

  // ════════════════════════════════════════════════════════════
  // ── FEATURE 1: SYLLABUS COMPLETION ──────────────────────────
  // ════════════════════════════════════════════════════════════

  Map<String, int> _scheduledMinutesPerSubject() {
    final map = <String, int>{};
    for (final tt in timetables) {
      for (final entry in tt.data.entries) {
        final parts = entry.key.split('_');
        if (parts.length < 2) continue;
        final pi = int.tryParse(parts[1]);
        if (pi == null || pi >= periods.length) continue;
        final p = periods[pi];
        if (p.isBreak) continue;
        final sid = entry.value.subjectId;
        map[sid] = (map[sid] ?? 0) + p.durationMinutes;
      }
    }
    return map;
  }

  double syllabusCompletion(SyllabusEntry entry) {
    final scheduled = _scheduledMinutesPerSubject()[entry.subjectId] ?? 0;
    final target = entry.totalHours * 60;
    if (target == 0) return 100.0;
    return (scheduled / target * 100).clamp(0.0, 100.0);
  }

  double get overallCompletion {
    if (syllabusEntries.isEmpty) return 0;
    return syllabusEntries.map(syllabusCompletion).reduce((a, b) => a + b) / syllabusEntries.length;
  }

  // ════════════════════════════════════════════════════════════
  // ── FEATURE 2: IMPOSSIBLE SCHEDULE DETECTION ─────────────────
  // ════════════════════════════════════════════════════════════

  List<ScheduleIssue> detectIssues() {
    final issues = <ScheduleIssue>[];
    final dayLoad = _weeklyLoadByDay();
    final weekTotal = dayLoad.values.fold(0, (a, b) => a + b);

    // 1. Weekly overload
    if (weekTotal > maxHoursPerWeek * 60) {
      issues.add(ScheduleIssue(level: IssueLevel.error,
        title: 'Weekly Overload',
        detail: 'Total ${(weekTotal / 60).toStringAsFixed(1)}h exceeds the ${maxHoursPerWeek}h/week limit.'));
    } else if (weekTotal > maxHoursPerWeek * 60 * 0.9) {
      issues.add(ScheduleIssue(level: IssueLevel.warning,
        title: 'Near Weekly Limit',
        detail: '${(weekTotal / 60).toStringAsFixed(1)}h is close to the ${maxHoursPerWeek}h limit.'));
    } else {
      issues.add(ScheduleIssue(level: IssueLevel.ok,
        title: 'Weekly Load OK',
        detail: '${(weekTotal / 60).toStringAsFixed(1)}h / ${maxHoursPerWeek}h per week.'));
    }

    // 2. Per-day overload
    for (final day in activeDays) {
      final mins = dayLoad[day] ?? 0;
      if (mins > maxHoursPerDay * 60) {
        issues.add(ScheduleIssue(level: IssueLevel.error,
          title: '$day Overloaded',
          detail: '${(mins / 60).toStringAsFixed(1)}h scheduled — max is ${maxHoursPerDay}h/day.'));
      }
    }

    // 3. Teacher double-booking in the same period
    for (int pi = 0; pi < periods.length; pi++) {
      if (periods[pi].isBreak) continue;
      final seen = <String, String>{};
      for (final day in activeDays) {
        final data = timetableData['${day}_$pi'];
        if (data == null) continue;
        final subj = subjects.where((s) => s.id == data.subjectId).firstOrNull;
        if (subj == null || subj.teacher.isEmpty) continue;
        final teacher = data.teacherOverride.isNotEmpty ? data.teacherOverride : subj.teacher;
        if (seen.containsKey(teacher)) {
          issues.add(ScheduleIssue(level: IssueLevel.error,
            title: 'Teacher Conflict — P${periods[pi].number}',
            detail: '$teacher is double-booked on ${seen[teacher]} and $day simultaneously.'));
        } else {
          seen[teacher] = day;
        }
      }
    }

    // 4. Subjects with no slots in current timetable
    for (final s in subjects) {
      final mins = _scheduledMinutesPerSubject()[s.id] ?? 0;
      if (mins == 0) {
        issues.add(ScheduleIssue(level: IssueLevel.warning,
          title: '${s.name} Unscheduled',
          detail: '${s.name} has no periods assigned. Use Auto Distribute.'));
      }
    }

    // 5. Syllabus coverage deficit
    for (final entry in syllabusEntries) {
      final pct = syllabusCompletion(entry);
      final subj = subjects.where((s) => s.id == entry.subjectId).firstOrNull;
      if (subj == null) continue;
      if (pct < 50) {
        issues.add(ScheduleIssue(level: IssueLevel.error,
          title: '${subj.name}: Low Syllabus Coverage',
          detail: 'Only ${pct.toStringAsFixed(0)}% of ${entry.totalHours}h target is scheduled.'));
      } else if (pct < 80) {
        issues.add(ScheduleIssue(level: IssueLevel.warning,
          title: '${subj.name}: Partial Coverage',
          detail: '${pct.toStringAsFixed(0)}% of syllabus hours are scheduled.'));
      }
    }

    setState(() => _lastIssues = issues);
    return issues;
  }

  // ════════════════════════════════════════════════════════════
  // ── FEATURE 3: AUTO DISTRIBUTE ────────────────────────────
  // ════════════════════════════════════════════════════════════

  void autoDistribute() {
    if (subjects.isEmpty) { _snack('Add subjects first!', Colors.orange); return; }

    final rng = Random();
    final nd  = <String, SlotData>{};

    // Day load tracker (minutes)
    final dayMins = <String, int>{};
    for (final d in activeDays) dayMins[d] = 0;

    // How many minutes each subject has been assigned
    final assignedMins = <String, int>{};
    for (final s in subjects) assignedMins[s.id] = 0;

    // Target = totalHours converted to minutes (spread evenly across all available slots)
    final targetMins = <String, int>{};
    for (final s in subjects) {
      final entry = syllabusEntries.where((e) => e.subjectId == s.id).firstOrNull;
      targetMins[s.id] = (entry?.totalHours ?? 64) * 60;
    }

    for (final day in activeDays) {
      String? lastSid;
      for (int pi = 0; pi < periods.length; pi++) {
        final p = periods[pi];
        if (p.isBreak) { lastSid = null; continue; }

        // Respect daily limit
        if ((dayMins[day]! + p.durationMinutes) > maxHoursPerDay * 60) continue;

        // Leave ~12% of slots free
        if (rng.nextDouble() > 0.88) continue;

        // Candidate subjects: not last, still below weekly target
        var candidates = subjects.where((s) =>
          s.id != lastSid &&
          assignedMins[s.id]! < targetMins[s.id]!
        ).toList();

        if (candidates.isEmpty) {
          // Fallback: any subject except the last one
          candidates = subjects.where((s) => s.id != lastSid).toList();
        }
        if (candidates.isEmpty) continue;

        // Sort by most behind target (descending gap)
        candidates.sort((a, b) =>
          ((targetMins[b.id]! - assignedMins[b.id]!) -
           (targetMins[a.id]! - assignedMins[a.id]!)));

        // Pick from top-3 with randomness to avoid monotony
        final pool    = candidates.take(min(3, candidates.length)).toList();
        final chosen  = pool[rng.nextInt(pool.length)];

        nd['${day}_$pi'] = SlotData(subjectId: chosen.id, teacherOverride: '', note: '');
        dayMins[day]        = dayMins[day]! + p.durationMinutes;
        assignedMins[chosen.id] = assignedMins[chosen.id]! + p.durationMinutes;
        lastSid = chosen.id;
      }
    }

    setState(() => currentTimetable.data.addAll(nd));
    detectIssues();
    _snack('Timetable distributed by syllabus targets ✓', Colors.green);
  }

  // ════════════════════════════════════════════════════════════
  // ── FEATURE 4: WEEKLY TEACHING LOAD ──────────────────────
  // ════════════════════════════════════════════════════════════

  /// Scheduled teaching minutes per active day
  Map<String, int> _weeklyLoadByDay() {
    final map = <String, int>{};
    for (final day in activeDays) {
      int mins = 0;
      for (int pi = 0; pi < periods.length; pi++) {
        if (periods[pi].isBreak) continue;
        if (timetableData.containsKey('${day}_$pi')) mins += periods[pi].durationMinutes;
      }
      map[day] = mins;
    }
    return map;
  }

  /// Minutes per teacher per subject
  Map<String, Map<String, int>> _teacherWeeklyLoad() {
    final map = <String, Map<String, int>>{};
    for (final day in activeDays) {
      for (int pi = 0; pi < periods.length; pi++) {
        if (periods[pi].isBreak) continue;
        final data = timetableData['${day}_$pi'];
        if (data == null) continue;
        final subj = subjects.where((s) => s.id == data.subjectId).firstOrNull;
        if (subj == null) continue;
        final teacher = data.teacherOverride.isNotEmpty ? data.teacherOverride : subj.teacher;
        if (teacher.isEmpty) continue;
        map[teacher] ??= {};
        map[teacher]![subj.name] = (map[teacher]![subj.name] ?? 0) + periods[pi].durationMinutes;
      }
    }
    return map;
  }

  // ════════════════════════════════════════════════════════════
  // ── ORIGINAL METHODS (preserved unchanged) ─────────────────
  // ════════════════════════════════════════════════════════════

  void buildPeriods() {
    periods.clear();
    int cursor = startTime.hour * 60 + startTime.minute;
    int end    = endTime.hour * 60 + endTime.minute;
    int count  = 0;
    while (cursor + periodDuration <= end) {
      count++;
      final ps = TimeOfDay(hour: cursor ~/ 60, minute: cursor % 60);
      cursor += periodDuration;
      final pe = TimeOfDay(hour: cursor ~/ 60, minute: cursor % 60);
      periods.add(PeriodEntry(isBreak: false, number: count, start: ps, end: pe));
      if (breakAfter > 0 && count % breakAfter == 0 && cursor + breakDuration <= end) {
        final bs = TimeOfDay(hour: cursor ~/ 60, minute: cursor % 60);
        cursor += breakDuration;
        final be = TimeOfDay(hour: cursor ~/ 60, minute: cursor % 60);
        periods.add(PeriodEntry(isBreak: true, number: 0, start: bs, end: be));
      }
    }
    setState(() {});
  }

  void _renumber() {
    int c = 0;
    for (final p in periods) { if (!p.isBreak) { c++; p.number = c; } }
  }

  void _snack(String msg, Color color) => ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(msg), backgroundColor: color, duration: const Duration(seconds: 2)));

  void addTimetable() {
    final ctrl = TextEditingController(text: 'Class ${String.fromCharCode(65 + timetables.length)}');
    showDialog(context: context, builder: (_) => AlertDialog(
      title: const Text('New Timetable'),
      content: TextField(controller: ctrl, decoration: const InputDecoration(labelText: 'Timetable Name'), autofocus: true),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: () {
          if (ctrl.text.trim().isNotEmpty) {
            setState(() {
              timetables.add(TimetableModel(id: DateTime.now().millisecondsSinceEpoch.toString(), name: ctrl.text.trim()));
              currentTimetableIndex = timetables.length - 1;
            });
            Navigator.pop(context);
          }
        }, child: const Text('Create')),
      ],
    ));
  }

  void renameTimetable(int index) {
    final ctrl = TextEditingController(text: timetables[index].name);
    showDialog(context: context, builder: (_) => AlertDialog(
      title: const Text('Rename Timetable'),
      content: TextField(controller: ctrl, decoration: const InputDecoration(labelText: 'Name'), autofocus: true),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: () {
          if (ctrl.text.trim().isNotEmpty) {
            setState(() => timetables[index].name = ctrl.text.trim());
            Navigator.pop(context);
          }
        }, child: const Text('Save')),
      ],
    ));
  }

  void deleteTimetable(int index) {
    if (timetables.length == 1) { _snack('Cannot delete the only timetable.', Colors.orange); return; }
    showDialog(context: context, builder: (_) => AlertDialog(
      title: const Text('Delete Timetable'),
      content: Text('Delete "${timetables[index].name}"? This cannot be undone.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: Colors.red),
          onPressed: () {
            setState(() {
              timetables.removeAt(index);
              if (currentTimetableIndex >= timetables.length) currentTimetableIndex = timetables.length - 1;
            });
            Navigator.pop(context);
          },
          child: const Text('Delete'),
        ),
      ],
    ));
  }

  Future<void> editPeriodTime(int i) async {
    final p = periods[i];
    final s = await showTimePicker(context: context, initialTime: p.start, helpText: 'Start Time');
    if (s == null) return;
    final e = await showTimePicker(context: context, initialTime: p.end, helpText: 'End Time');
    if (e == null) return;
    setState(() { p.start = s; p.end = e; });
  }

  void addPeriodAt(int insertAfterIndex, {required bool isBreak}) {
    TimeOfDay ns = const TimeOfDay(hour: 8, minute: 0);
    int dur = isBreak ? breakDuration : periodDuration;
    if (periods.isNotEmpty && insertAfterIndex >= 0) {
      final ref = periods[insertAfterIndex];
      final m = ref.end.hour * 60 + ref.end.minute;
      ns = TimeOfDay(hour: m ~/ 60, minute: m % 60);
    }
    final m2 = ns.hour * 60 + ns.minute + dur;
    final ne = TimeOfDay(hour: m2 ~/ 60, minute: m2 % 60);
    setState(() {
      periods.insert(insertAfterIndex + 1, PeriodEntry(isBreak: isBreak, number: 0, start: ns, end: ne));
      _renumber();
    });
  }

  void deletePeriod(int i) {
    setState(() { periods.removeAt(i); _renumber(); });
  }

  void showInsertPeriodMenu(int afterIndex) {
    showDialog(context: context, builder: (_) => AlertDialog(
      title: Text('Insert after ${periods[afterIndex].isBreak ? "Break" : "Period ${periods[afterIndex].number}"}'),
      content: const Text('What would you like to insert?'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        OutlinedButton.icon(
          icon: const Icon(Icons.free_breakfast, size: 16), label: const Text('Break'),
          style: OutlinedButton.styleFrom(foregroundColor: Colors.cyan),
          onPressed: () { addPeriodAt(afterIndex, isBreak: true); Navigator.pop(context); },
        ),
        FilledButton.icon(
          icon: const Icon(Icons.add, size: 16), label: const Text('Period'),
          onPressed: () { addPeriodAt(afterIndex, isBreak: false); Navigator.pop(context); },
        ),
      ],
    ));
  }

  void addDay(String day) {
    setState(() {
      activeDays.add(day);
      activeDays.sort((a, b) => allDays.indexOf(a) - allDays.indexOf(b));
    });
  }

  void removeDay(String day) {
    if (activeDays.length == 1) { _snack('Need at least 1 day.', Colors.orange); return; }
    setState(() {
      activeDays.remove(day);
      for (final tt in timetables) tt.data.removeWhere((k, v) => k.startsWith('${day}_'));
    });
  }

  void addSubject() {
    if (nameCtrl.text.trim().isEmpty) { _snack('Enter a subject name!', Colors.orange); return; }
    setState(() {
      final newSubj = Subject(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        name: nameCtrl.text.trim(), teacher: teacherCtrl.text.trim(), color: pickedColor.value,
      );
      subjects.add(newSubj);
      syllabusEntries.add(SyllabusEntry(subjectId: newSubj.id, totalHours: 64));
      nameCtrl.clear(); teacherCtrl.clear();
    });
  }

  void autoGenerate() {
    if (subjects.isEmpty) { _snack('Add a subject first!', Colors.orange); return; }
    final rng = Random();
    final nd = <String, SlotData>{};
    for (final day in activeDays) {
      String? last;
      for (int pi = 0; pi < periods.length; pi++) {
        if (periods[pi].isBreak) { last = null; continue; }
        if (rng.nextDouble() > 0.85) continue;
        Subject s;
        if (subjects.length == 1) { s = subjects[0]; }
        else { Subject pk; int att = 0; do { pk = subjects[rng.nextInt(subjects.length)]; att++; } while (pk.id == last && att < 10); s = pk; }
        last = s.id;
        nd['${day}_$pi'] = SlotData(subjectId: s.id, teacherOverride: '', note: '');
      }
    }
    setState(() => currentTimetable.data.addAll(nd));
    _snack('Timetable generated!', Colors.green);
  }

  Future<void> openSlot(String day, int pi) async {
    final p = periods[pi];
    if (p.isBreak) return;
    final key = '${day}_$pi';
    final result = await showDialog<SlotData?>(context: context, builder: (_) => SlotDialog(
      subjects: subjects, slotLabel: '$day — ${p.label}', existing: timetableData[key]));
    if (result != null) { setState(() => currentTimetable.data[key] = result); }
    else if (timetableData.containsKey(key)) { setState(() => currentTimetable.data.remove(key)); }
  }

  void showTeacherTimetable(Subject teacher) {
    showDialog(context: context, builder: (_) => Dialog(
      insetPadding: const EdgeInsets.all(24),
      child: Container(
        width: 700, constraints: const BoxConstraints(maxHeight: 600),
        child: Column(children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Color(teacher.color).withOpacity(0.15),
              border: Border(bottom: BorderSide(color: Color(teacher.color).withOpacity(0.3)))),
            child: Row(children: [
              CircleAvatar(backgroundColor: Color(teacher.color), radius: 18,
                child: Text(teacher.name[0], style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(teacher.teacher.isNotEmpty ? teacher.teacher : teacher.name,
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                Text('Subject: ${teacher.name}', style: const TextStyle(fontSize: 12, color: Colors.white54)),
              ])),
              IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
            ]),
          ),
          Expanded(child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: SingleChildScrollView(child: Padding(
            padding: const EdgeInsets.all(12),
            child: DataTable(
              headingRowColor: WidgetStateProperty.all(Theme.of(context).colorScheme.surfaceContainerHighest),
              dataRowMinHeight: 52, dataRowMaxHeight: 52, columnSpacing: 12,
              columns: [
                const DataColumn(label: Text('Period', style: TextStyle(fontWeight: FontWeight.bold))),
                ...activeDays.map((d) => DataColumn(label: Text(d, style: const TextStyle(fontWeight: FontWeight.bold)))),
              ],
              rows: List.generate(periods.length, (pi) {
                final p = periods[pi];
                return DataRow(
                  color: p.isBreak ? WidgetStateProperty.all(Colors.cyan.withOpacity(0.05)) : null,
                  cells: [
                    DataCell(SizedBox(width: 110, child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(p.isBreak ? '☕ Break' : 'Period ${p.number}',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: p.isBreak ? Colors.cyan : Colors.white70)),
                      Text(p.label, style: const TextStyle(fontSize: 10, color: Colors.white38)),
                    ]))),
                    ...activeDays.map((d) {
                      if (p.isBreak) return DataCell(Center(child: Text('— BREAK —', style: TextStyle(fontSize: 10, color: Colors.cyan))));
                      final key = '${d}_$pi';
                      final data = timetableData[key];
                      final subj = data != null ? subjects.where((s) => s.id == data.subjectId).firstOrNull : null;
                      final mine = subj?.id == teacher.id;
                      return DataCell(Container(
                        width: 110, height: 44,
                        decoration: mine
                          ? BoxDecoration(color: Color(teacher.color).withOpacity(0.15),
                              border: Border(left: BorderSide(color: Color(teacher.color), width: 3)),
                              borderRadius: BorderRadius.circular(4))
                          : BoxDecoration(borderRadius: BorderRadius.circular(4), border: Border.all(color: Colors.white10)),
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        child: mine
                          ? Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(teacher.name, style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(teacher.color))),
                              if (data!.note.isNotEmpty) Text(data.note, style: const TextStyle(fontSize: 9, color: Colors.white38, fontStyle: FontStyle.italic)),
                            ])
                          : const Center(child: Text('—', style: TextStyle(color: Colors.white12, fontSize: 12))),
                      ));
                    }),
                  ],
                );
              }),
            ),
          )))),
        ]),
      ),
    ));
  }

  void showPeriodManager() {
    showDialog(context: context, builder: (_) => StatefulBuilder(builder: (ctx, setD) {
      return Dialog(
        insetPadding: const EdgeInsets.all(24),
        child: Container(
          width: 460, constraints: const BoxConstraints(maxHeight: 580),
          child: Column(children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Colors.white12))),
              child: Row(children: [
                const Icon(Icons.schedule, size: 18, color: Colors.teal),
                const SizedBox(width: 8),
                const Expanded(child: Text('Manage Periods & Breaks', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold))),
                IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(ctx)),
              ]),
            ),
            Expanded(child: ReorderableListView.builder(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
              itemCount: periods.length,
              onReorder: (old, nw) {
                setState(() { if (nw > old) nw--; final item = periods.removeAt(old); periods.insert(nw, item); _renumber(); });
                setD(() {});
              },
              itemBuilder: (ctx, i) {
                final p = periods[i];
                return Container(
                  key: ValueKey('pm_$i${p.isBreak}${p.start.hour}${p.start.minute}'),
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: p.isBreak ? Colors.cyan.withOpacity(0.08) : Colors.white.withOpacity(0.05),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: p.isBreak ? Colors.cyan.withOpacity(0.3) : Colors.white12)),
                  child: Row(children: [
                    const Icon(Icons.drag_handle, size: 16, color: Colors.white24),
                    const SizedBox(width: 8),
                    Container(width: 30, height: 30, alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: p.isBreak ? Colors.cyan.withOpacity(0.2) : Colors.purple.withOpacity(0.3),
                        borderRadius: BorderRadius.circular(6)),
                      child: Text(p.isBreak ? '☕' : '${p.number}',
                        style: TextStyle(fontSize: p.isBreak ? 13 : 12, fontWeight: FontWeight.bold,
                          color: p.isBreak ? Colors.cyan : Colors.white70))),
                    const SizedBox(width: 10),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(p.isBreak ? 'Break' : 'Period ${p.number}',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold,
                          color: p.isBreak ? Colors.cyan : Colors.white70)),
                      Text(p.label, style: const TextStyle(fontSize: 11, color: Colors.white38)),
                    ])),
                    IconButton(icon: const Icon(Icons.add_circle_outline, size: 16), color: Colors.green.withOpacity(0.7), tooltip: 'Insert after',
                      onPressed: () { Navigator.pop(ctx); showInsertPeriodMenu(i); }),
                    IconButton(icon: const Icon(Icons.access_time, size: 16), color: Colors.white54, tooltip: 'Edit time',
                      onPressed: () async { await editPeriodTime(periods.indexOf(p)); setD(() {}); }),
                    IconButton(icon: const Icon(Icons.delete_outline, size: 16), color: Colors.redAccent, tooltip: 'Delete',
                      onPressed: () { setState(() { deletePeriod(periods.indexOf(p)); }); setD(() {}); }),
                  ]),
                );
              },
            )),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(border: Border(top: BorderSide(color: Colors.white12))),
              child: Row(children: [
                Expanded(child: OutlinedButton.icon(
                  icon: const Icon(Icons.add, size: 16), label: const Text('Add Period'),
                  style: OutlinedButton.styleFrom(foregroundColor: Colors.purple),
                  onPressed: () { addPeriodAt(periods.length - 1, isBreak: false); setD(() {}); },
                )),
                const SizedBox(width: 8),
                Expanded(child: OutlinedButton.icon(
                  icon: const Icon(Icons.free_breakfast, size: 16), label: const Text('Add Break'),
                  style: OutlinedButton.styleFrom(foregroundColor: Colors.cyan),
                  onPressed: () { addPeriodAt(periods.length - 1, isBreak: true); setD(() {}); },
                )),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  icon: const Icon(Icons.refresh, size: 16), label: const Text('Reset'),
                  style: OutlinedButton.styleFrom(foregroundColor: Colors.orange),
                  onPressed: () { buildPeriods(); setD(() {}); },
                ),
              ]),
            ),
          ]),
        ),
      );
    }));
  }

  // ════════════════════════════════════════════════════════════
  // ── SIDEBAR PANELS ──────────────────────────────────────────
  // ════════════════════════════════════════════════════════════

  Widget _syllabusPanel() {
    final scheduledMins   = _scheduledMinutesPerSubject();
    final periodDurH      = periodDuration / 60.0;

    // Teaching periods per day (no breaks)
    final teachingPerDay  = periods.where((p) => !p.isBreak).length;
    // Total teaching slots available per week across all days
    final totalSlotsPerWeek = activeDays.length * teachingPerDay;

    // Fair h/week per subject = totalHours / semesterWeeks
    // Fair periods/week per subject = hPerWeek / periodDurH
    // (these are auto-calculated — user only enters totalHours)

    final totalTargetH    = syllabusEntries.fold(0, (s, e) => s + e.totalHours);
    final totalScheduledH = scheduledMins.values.fold(0, (s, v) => s + v) / 60.0;
    final overall         = totalTargetH == 0 ? 0.0
        : (totalScheduledH / totalTargetH * 100).clamp(0.0, 100.0);

    return ListView(padding: const EdgeInsets.all(16), children: [

      // ── SEMESTER WEEKS INPUT ──────────────────────────
      Row(children: [
        const Icon(Icons.date_range, size: 14, color: Colors.white38),
        const SizedBox(width: 6),
        const Text('Semester Weeks', style: TextStyle(fontSize: 12, color: Colors.white54)),
        const Spacer(),
        SizedBox(width: 60, child: TextField(
          key: ValueKey(semesterWeeks),
          controller: TextEditingController(text: semesterWeeks.toString()),
          keyboardType: TextInputType.number, textAlign: TextAlign.center,
          decoration: InputDecoration(
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
          ),
          onChanged: (v) { final n = int.tryParse(v); if (n != null && n > 0) setState(() => semesterWeeks = n); },
        )),
      ]),
      const SizedBox(height: 14),

      // ── TOTAL HOURS SUMMARY CARD ──────────────────────
      Container(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
        decoration: BoxDecoration(
          color: _progressColor(overall).withOpacity(0.1),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: _progressColor(overall).withOpacity(0.35))),
        child: Column(children: [
          Row(children: [
            Icon(Icons.menu_book_rounded, size: 16, color: _progressColor(overall)),
            const SizedBox(width: 8),
            const Text('Total Syllabus Hours', style: TextStyle(fontSize: 12, color: Colors.white54)),
            const Spacer(),
            Text('${overall.toStringAsFixed(0)}%',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: _progressColor(overall))),
          ]),
          const SizedBox(height: 12),
          Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
            _totalHoursBubble('Scheduled', '${totalScheduledH.toStringAsFixed(1)}h', Colors.teal),
            Container(width: 1, height: 36, color: Colors.white12),
            _totalHoursBubble('Target', '${totalTargetH}h', Colors.white54),
            Container(width: 1, height: 36, color: Colors.white12),
            _totalHoursBubble('Remaining',
              '${(totalTargetH - totalScheduledH).clamp(0.0, double.infinity).toStringAsFixed(1)}h',
              totalScheduledH >= totalTargetH ? Colors.green : Colors.orange),
          ]),
        ]),
      ),

      const SizedBox(height: 20),
      _sectionLabel('Per Subject'),

      ...syllabusEntries.map((entry) {
        final subj = subjects.where((s) => s.id == entry.subjectId).firstOrNull;
        if (subj == null) return const SizedBox.shrink();
        final color = Color(subj.color);

        // ── AUTO CALCULATIONS ─────────────────────────
        // 1. Total periods needed = totalHours / periodDurH
        final periodsNeeded = periodDurH == 0 ? 1
            : (entry.totalHours / periodDurH).ceil();

        // 2. h/week = totalHours / semesterWeeks
        final hPerWeek = semesterWeeks == 0 ? entry.totalHours.toDouble()
            : entry.totalHours / semesterWeeks;

        // 3. Periods/week = hPerWeek / periodDurH
        final periodsPerWeek = periodDurH == 0 ? 0.0 : hPerWeek / periodDurH;

        // 4. Slots assigned in timetable for this subject
        int slotsAssigned = 0;
        for (final day in activeDays) {
          for (int pi = 0; pi < periods.length; pi++) {
            if (periods[pi].isBreak) continue;
            final data = timetableData['${day}_$pi'];
            if (data != null && data.subjectId == subj.id) slotsAssigned++;
          }
        }

        final scheduledH = (scheduledMins[subj.id] ?? 0) / 60.0;
        final pct = entry.totalHours == 0 ? 100.0
            : (scheduledH / entry.totalHours * 100).clamp(0.0, 100.0);

        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: color.withOpacity(0.06),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: color.withOpacity(0.2))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [

            // ── Header row ────────────────────────────
            Row(children: [
              CircleAvatar(backgroundColor: color, radius: 8),
              const SizedBox(width: 8),
              Expanded(child: Text(subj.name,
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13))),
              Text('${pct.toStringAsFixed(0)}%',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12,
                  color: _progressColor(pct))),
            ]),
            const SizedBox(height: 8),

            // ── Auto-info row ─────────────────────────
            Row(children: [
              _autoChip('${entry.totalHours}h total', color),
              const SizedBox(width: 6),
              _autoChip('${hPerWeek.toStringAsFixed(1)}h/wk', color),
              const SizedBox(width: 6),
              _autoChip('${periodsPerWeek.toStringAsFixed(1)} per/wk', color),
            ]),
            const SizedBox(height: 10),

            // ── Segmented bar ─────────────────────────
            // Each block = 1 period needed to complete syllabus
            // Filled (bright) = slot assigned in timetable
            // Empty (dim)     = still needs to be scheduled
            LayoutBuilder(builder: (ctx, box) {
              final segCount = periodsNeeded.clamp(1, 80);
              final filled   = slotsAssigned.clamp(0, segCount);
              return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(
                  height: 20,
                  child: Row(
                    children: List.generate(segCount, (i) => Expanded(
                      child: Container(
                        margin: const EdgeInsets.symmetric(horizontal: 0.8),
                        decoration: BoxDecoration(
                          color: i < filled
                            ? color.withOpacity(0.80)
                            : Colors.white.withOpacity(0.08),
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    )),
                  ),
                ),
                const SizedBox(height: 5),
                Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                  Text('$slotsAssigned / $periodsNeeded periods slotted',
                    style: TextStyle(fontSize: 10,
                      color: slotsAssigned >= periodsNeeded ? Colors.green : color.withOpacity(0.7),
                      fontWeight: FontWeight.w600)),
                  Text('${scheduledH.toStringAsFixed(1)}h of ${entry.totalHours}h',
                    style: const TextStyle(fontSize: 10, color: Colors.white38)),
                ]),
              ]);
            }),

            const SizedBox(height: 10),
            // ── Only input: total hours ───────────────
            _inlineNumField('Total Hours', entry.totalHours,
              (v) => setState(() => entry.totalHours = v)),
          ]),
        );
      }),
    ]);
  }

  Widget _analysisPanel() {
    return ListView(padding: const EdgeInsets.all(16), children: [
      Row(children: [
        Expanded(child: FilledButton.icon(
          onPressed: detectIssues,
          icon: const Icon(Icons.search, size: 16), label: const Text('Run Analysis'),
          style: FilledButton.styleFrom(backgroundColor: Colors.indigo),
        )),
      ]),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(child: _inlineNumField('Max h/day', maxHoursPerDay, (v) => setState(() => maxHoursPerDay = v))),
        const SizedBox(width: 8),
        Expanded(child: _inlineNumField('Max h/week', maxHoursPerWeek, (v) => setState(() => maxHoursPerWeek = v))),
      ]),
      const SizedBox(height: 14),
      if (_lastIssues.isEmpty)
        const Text('Tap "Run Analysis" to detect schedule issues.',
          style: TextStyle(fontSize: 12, color: Colors.white38)),
      ..._lastIssues.map((issue) {
        final color = issue.level == IssueLevel.error ? Colors.red
          : issue.level == IssueLevel.warning ? Colors.orange : Colors.green;
        final icon = issue.level == IssueLevel.error ? Icons.error_outline
          : issue.level == IssueLevel.warning ? Icons.warning_amber_outlined : Icons.check_circle_outline;
        return Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: color.withOpacity(0.07),
            borderRadius: BorderRadius.circular(10),
            border: Border(left: BorderSide(color: color, width: 3))),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, size: 16, color: color),
            const SizedBox(width: 10),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(issue.title, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: color)),
              const SizedBox(height: 3),
              Text(issue.detail, style: const TextStyle(fontSize: 11, color: Colors.white60)),
            ])),
          ]),
        );
      }),
    ]);
  }

  Widget _distributePanel() {
    return ListView(padding: const EdgeInsets.all(16), children: [
      _sectionLabel('Smart Auto Distribute'),
      const Text(
        'Distributes subjects respecting:\n'
        '  • Syllabus h/week targets\n'
        '  • Max hours per day limit\n'
        '  • No back-to-back same subject\n'
        '  • Most-behind subjects get priority',
        style: TextStyle(fontSize: 12, color: Colors.white54, height: 1.65)),
      const SizedBox(height: 16),
      FilledButton.icon(
        onPressed: autoDistribute,
        icon: const Icon(Icons.auto_fix_high), label: const Text('Distribute by Syllabus'),
        style: FilledButton.styleFrom(backgroundColor: Colors.purple, foregroundColor: Colors.white),
      ),
      const SizedBox(height: 8),
      FilledButton.icon(
        onPressed: autoGenerate,
        icon: const Icon(Icons.shuffle), label: const Text('Random Fill'),
        style: FilledButton.styleFrom(backgroundColor: Colors.blueGrey, foregroundColor: Colors.white),
      ),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        onPressed: () => setState(() => currentTimetable.data.clear()),
        icon: const Icon(Icons.clear_all, size: 16), label: const Text('Clear Timetable'),
        style: OutlinedButton.styleFrom(foregroundColor: Colors.red),
      ),
      const Divider(height: 28),
      _sectionLabel('Weekly Hour Targets per Subject'),
      ...syllabusEntries.map((entry) {
        final subj = subjects.where((s) => s.id == entry.subjectId).firstOrNull;
        if (subj == null) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(children: [
            CircleAvatar(backgroundColor: Color(subj.color), radius: 7),
            const SizedBox(width: 8),
            Expanded(child: Text(subj.name, style: const TextStyle(fontSize: 12))),
            SizedBox(width: 80, child: _inlineNumField('Total h', entry.totalHours,
              (v) => setState(() => entry.totalHours = v))),
          ]),
        );
      }),
    ]);
  }

  Widget _loadPanel() {
    final dayLoad     = _weeklyLoadByDay();
    final teacherLoad = _teacherWeeklyLoad();
    final totalMins   = dayLoad.values.fold(0, (a, b) => a + b);
    final maxMins     = activeDays.map((d) => dayLoad[d] ?? 0).fold(0, max<int>);
    final limitMins   = maxHoursPerDay * 60;

    // Count only teaching periods (not breaks) per day
    final teachingPeriodsCount = periods.where((p) => !p.isBreak).length;

    return ListView(padding: const EdgeInsets.all(16), children: [
      // ── TOTAL HOURS ONLY ──────────────────────────────
      Container(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
        decoration: BoxDecoration(
          color: Colors.purple.withOpacity(0.1),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Colors.purple.withOpacity(0.3))),
        child: Row(children: [
          const Icon(Icons.schedule, size: 18, color: Colors.purple),
          const SizedBox(width: 10),
          const Text('Total Hours / Week', style: TextStyle(fontSize: 12, color: Colors.white54)),
          const Spacer(),
          Text('${(totalMins / 60).toStringAsFixed(1)}h',
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.purple)),
        ]),
      ),
      const SizedBox(height: 16),

      // ── BAR CHART — each bar divided into period segments ──
      _sectionLabel('Load by Day (divided by period)'),
      ...activeDays.map((day) {
        final mins    = dayLoad[day] ?? 0;
        final frac    = maxMins == 0 ? 0.0 : mins / (maxMins * 1.15);
        final isOver  = mins > limitMins;
        final isNear  = !isOver && mins > limitMins * 0.85;
        final barColor = isOver ? Colors.red : isNear ? Colors.orange : Colors.teal;

        // Collect per-period minutes for this day (teaching periods only)
        final periodMins = <int>[];
        for (int pi = 0; pi < periods.length; pi++) {
          if (periods[pi].isBreak) continue;
          final hasSlot = timetableData.containsKey('${day}_$pi');
          periodMins.add(hasSlot ? periods[pi].durationMinutes : 0);
        }

        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            SizedBox(width: 34, child: Text(day,
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600))),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              // Segmented bar
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: SizedBox(
                  height: 28,
                  child: LayoutBuilder(builder: (context, constraints) {
                    final totalW = constraints.maxWidth;
                    return Stack(children: [
                      // Background track
                      Container(width: totalW, height: 28, color: Colors.white10),
                      // Filled portion with period dividers
                      if (mins > 0)
                        FractionallySizedBox(
                          widthFactor: frac.clamp(0.0, 1.0),
                          child: Container(
                            height: 28,
                            color: barColor.withOpacity(0.65),
                          ),
                        ),
                      // Period divider lines drawn over the bar
                      if (teachingPeriodsCount > 1)
                        ...List.generate(teachingPeriodsCount - 1, (i) {
                          final dividerX = totalW * ((i + 1) / teachingPeriodsCount);
                          return Positioned(
                            left: dividerX,
                            top: 0, bottom: 0,
                            child: Container(width: 1, color: Colors.black26),
                          );
                        }),
                      // Hour label
                      Positioned.fill(child: Align(
                        alignment: Alignment.centerLeft,
                        child: Padding(padding: const EdgeInsets.only(left: 8),
                          child: Text('${(mins / 60).toStringAsFixed(1)}h',
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold,
                              color: frac > 0.25 ? Colors.white : Colors.white54))))),
                      if (isOver) Positioned(right: 6, top: 0, bottom: 0,
                        child: const Center(child: Icon(Icons.warning_amber, size: 14, color: Colors.red))),
                    ]);
                  }),
                ),
              ),
              // Period tick labels below bar
              if (teachingPeriodsCount > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Row(
                    children: List.generate(teachingPeriodsCount, (i) => Expanded(
                      child: Text('P${i + 1}',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 9,
                          color: (i < periodMins.length && periodMins[i] > 0)
                            ? barColor : Colors.white24,
                          fontWeight: (i < periodMins.length && periodMins[i] > 0)
                            ? FontWeight.bold : FontWeight.normal,
                        )),
                    )),
                  ),
                ),
            ])),
            const SizedBox(width: 8),
            Text('/${maxHoursPerDay}h', style: const TextStyle(fontSize: 10, color: Colors.white38)),
          ]),
        );
      }),

      const Divider(height: 24),

      // Per subject
      _sectionLabel('Load by Subject'),
      ...(() {
        final subjMins = _scheduledMinutesPerSubject();
        return subjects.map((s) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(children: [
            CircleAvatar(backgroundColor: Color(s.color), radius: 7),
            const SizedBox(width: 8),
            Expanded(child: Text(s.name, style: const TextStyle(fontSize: 12))),
            Text('${((subjMins[s.id] ?? 0) / 60).toStringAsFixed(1)}h/wk',
              style: const TextStyle(fontSize: 11, color: Colors.white60)),
          ]),
        )).toList();
      })(),

      if (teacherLoad.isNotEmpty) ...[
        const Divider(height: 24),
        _sectionLabel('Load by Teacher'),
        ...teacherLoad.entries.map((entry) {
          final totalT = entry.value.values.fold(0, (a, b) => a + b);
          return Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.04),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.white10)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Icon(Icons.person_outline, size: 14, color: Colors.white54),
                const SizedBox(width: 6),
                Expanded(child: Text(entry.key, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12))),
                Text('${(totalT / 60).toStringAsFixed(1)}h total', style: const TextStyle(fontSize: 11, color: Colors.white54)),
              ]),
              const SizedBox(height: 6),
              ...entry.value.entries.map((sub) => Padding(
                padding: const EdgeInsets.only(left: 20, top: 2),
                child: Row(children: [
                  Expanded(child: Text(sub.key, style: const TextStyle(fontSize: 11, color: Colors.white60))),
                  Text('${(sub.value / 60).toStringAsFixed(1)}h', style: const TextStyle(fontSize: 11, color: Colors.white38)),
                ]),
              )),
            ]),
          );
        }),
      ],
    ]);
  }

  Widget _settingsPanel() {
    return ListView(padding: const EdgeInsets.all(16), children: [
      _sectionLabel('Days'),
      Wrap(spacing: 6, runSpacing: 6, children: allDays.map((d) {
        final active = activeDays.contains(d);
        return FilterChip(
          label: Text(d), selected: active,
          deleteIcon: active && activeDays.length > 1 ? const Icon(Icons.close, size: 14) : null,
          onDeleted: active && activeDays.length > 1 ? () => removeDay(d) : null,
          onSelected: (v) { if (v) addDay(d); else removeDay(d); },
        );
      }).toList()),
      const SizedBox(height: 16),
      _sectionLabel('Time Settings'),
      _timePicker('Start Time', startTime, (t) => setState(() { startTime = t; buildPeriods(); })),
      _timePicker('End Time',   endTime,   (t) => setState(() { endTime   = t; buildPeriods(); })),
      _dropdownRow('Period Duration', periodDuration, [30, 45, 60, 90], 'min', (v) { periodDuration = v; buildPeriods(); }),
      _numberField('Break after period #', breakAfter,     (v) { breakAfter    = v; buildPeriods(); }),
      _numberField('Break duration (min)', breakDuration,  (v) { breakDuration = v; buildPeriods(); }),
      const SizedBox(height: 12),
      FilledButton.icon(onPressed: buildPeriods, icon: const Icon(Icons.refresh), label: const Text('Regenerate Grid')),
      const SizedBox(height: 8),
      FilledButton.icon(onPressed: showPeriodManager, icon: const Icon(Icons.schedule), label: const Text('Manage Periods & Breaks'),
        style: FilledButton.styleFrom(backgroundColor: Colors.teal, foregroundColor: Colors.white)),
      const Divider(height: 32),
      _sectionLabel('Teacher Timetables'),
      const Text("Tap View to see a teacher's schedule", style: TextStyle(fontSize: 11, color: Colors.white38)),
      const SizedBox(height: 8),
      ...subjects.where((s) => s.teacher.isNotEmpty).map((s) => Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: Color(s.color).withOpacity(0.07),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Color(s.color).withOpacity(0.25))),
        child: Row(children: [
          CircleAvatar(backgroundColor: Color(s.color), radius: 14,
            child: Text(s.teacher[0], style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold))),
          const SizedBox(width: 10),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s.teacher, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
            Text(s.name, style: const TextStyle(fontSize: 10, color: Colors.white54)),
          ])),
          TextButton(onPressed: () => showTeacherTimetable(s),
            style: TextButton.styleFrom(foregroundColor: Color(s.color), minimumSize: const Size(0, 0),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4)),
            child: const Row(mainAxisSize: MainAxisSize.min, children: [
              Text('View', style: TextStyle(fontSize: 12)), SizedBox(width: 2), Icon(Icons.open_in_new, size: 12)])),
        ]),
      )),
      const Divider(height: 32),
      _sectionLabel('Subjects'),
      if (subjects.isEmpty) const Padding(padding: EdgeInsets.symmetric(vertical: 8),
        child: Text('No subjects yet.', style: TextStyle(fontSize: 12, color: Colors.white54))),
      ...subjects.map((s) => ListTile(
        contentPadding: EdgeInsets.zero, dense: true,
        leading: CircleAvatar(backgroundColor: Color(s.color), radius: 8),
        title: Text(s.name, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
        subtitle: s.teacher.isNotEmpty ? Text(s.teacher, style: const TextStyle(fontSize: 11)) : null,
        trailing: IconButton(icon: const Icon(Icons.close, size: 16), onPressed: () => setState(() {
          subjects.removeWhere((x) => x.id == s.id);
          syllabusEntries.removeWhere((e) => e.subjectId == s.id);
          for (final tt in timetables) tt.data.removeWhere((k, v) => v.subjectId == s.id);
        })),
      )),
      const SizedBox(height: 12),
      _sectionLabel('Add New Subject'),
      TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Subject Name', hintText: 'e.g. Mathematics', isDense: true)),
      const SizedBox(height: 8),
      TextField(controller: teacherCtrl, decoration: const InputDecoration(labelText: 'Teacher Name', hintText: 'e.g. Mr. Smith', isDense: true)),
      const SizedBox(height: 10),
      _sectionLabel('Pick Color'),
      Wrap(spacing: 8, children: [0xFF6C63FF, 0xFF00BCD4, 0xFFE91E63, 0xFFFF9800, 0xFF4CAF50, 0xFFFF5252, 0xFF795548, 0xFF607D8B].map((c) => GestureDetector(
        onTap: () => setState(() => pickedColor = Color(c)),
        child: Container(width: 28, height: 28, decoration: BoxDecoration(
          color: Color(c), shape: BoxShape.circle,
          border: pickedColor.value == c ? Border.all(color: Colors.white, width: 2.5) : null,
          boxShadow: pickedColor.value == c ? [BoxShadow(color: Color(c).withOpacity(0.5), blurRadius: 6)] : null)),
      )).toList()),
      const SizedBox(height: 12),
      OutlinedButton.icon(onPressed: addSubject, icon: const Icon(Icons.add), label: const Text('Add Subject')),
      const SizedBox(height: 20),
    ]);
  }

  // ════════════════════════════════════════════════════════════
  // ── BUILD ────────────────────────────────────────────────────
  // ════════════════════════════════════════════════════════════
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('TimeGrid — Timetable Generator', style: TextStyle(fontWeight: FontWeight.bold)),
        actions: [
          OutlinedButton.icon(onPressed: showPeriodManager,
            icon: const Icon(Icons.schedule, size: 16), label: const Text('Manage Periods'),
            style: OutlinedButton.styleFrom(foregroundColor: Colors.white70)),
          const SizedBox(width: 8),
          FilledButton.icon(onPressed: autoDistribute,
            icon: const Icon(Icons.auto_fix_high), label: const Text('Smart Distribute'),
            style: FilledButton.styleFrom(backgroundColor: Colors.purple, foregroundColor: Colors.white)),
          const SizedBox(width: 8),
          FilledButton.icon(onPressed: detectIssues,
            icon: const Icon(Icons.search), label: const Text('Analyze'),
            style: FilledButton.styleFrom(backgroundColor: Colors.indigo, foregroundColor: Colors.white)),
          const SizedBox(width: 8),
          TextButton.icon(onPressed: () => setState(() => currentTimetable.data.clear()),
            icon: const Icon(Icons.clear_all), label: const Text('Clear')),
          const SizedBox(width: 8),
        ],
      ),
      body: Column(children: [
        // ── TIMETABLE TABS ───────────────────────────────
        Container(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          child: Row(children: [
            Expanded(child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [
              ...List.generate(timetables.length, (i) {
                final tt = timetables[i];
                final selected = i == currentTimetableIndex;
                return GestureDetector(
                  onTap: () => setState(() => currentTimetableIndex = i),
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(
                      color: selected ? Theme.of(context).colorScheme.surface : Colors.transparent,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: selected ? Colors.purple.withOpacity(0.5) : Colors.transparent)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Text(tt.name, style: TextStyle(fontSize: 13,
                        fontWeight: selected ? FontWeight.bold : FontWeight.normal,
                        color: selected ? Colors.white : Colors.white54)),
                      const SizedBox(width: 6),
                      InkWell(onTap: () => renameTimetable(i), child: const Icon(Icons.edit, size: 12, color: Colors.white38)),
                      const SizedBox(width: 4),
                      InkWell(onTap: () => deleteTimetable(i), child: const Icon(Icons.close, size: 12, color: Colors.white38)),
                    ]),
                  ),
                );
              }),
            ]))),
            Padding(padding: const EdgeInsets.symmetric(horizontal: 8),
              child: TextButton.icon(onPressed: addTimetable,
                icon: const Icon(Icons.add, size: 16), label: const Text('New'),
                style: TextButton.styleFrom(foregroundColor: Colors.purple))),
          ]),
        ),

        Expanded(child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [

          // ── TABBED SIDEBAR ───────────────────────────
          Container(
            width: 310,
            decoration: BoxDecoration(border: Border(right: BorderSide(color: Theme.of(context).dividerColor))),
            child: Column(children: [
              TabBar(
                controller: _sidebarTab,
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                labelStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                unselectedLabelStyle: const TextStyle(fontSize: 11),
                tabs: const [
                  Tab(icon: Icon(Icons.settings, size: 14),   text: 'Settings'),
                  Tab(icon: Icon(Icons.book, size: 14),        text: 'Syllabus'),
                  Tab(icon: Icon(Icons.search, size: 14),      text: 'Analysis'),
                  Tab(icon: Icon(Icons.bar_chart, size: 14),   text: 'Load'),
                ],
              ),
              Expanded(child: TabBarView(
                controller: _sidebarTab,
                children: [
                  _settingsPanel(),
                  _syllabusPanel(),
                  _analysisPanel(),
                  _loadPanel(),
                ],
              )),
            ]),
          ),

          // ── TIMETABLE GRID ───────────────────────────
          Expanded(child: periods.isEmpty
            ? const Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(Icons.calendar_today, size: 48, color: Colors.white24),
                SizedBox(height: 16),
                Text('No periods.\nAdjust settings and tap Regenerate.',
                  textAlign: TextAlign.center, style: TextStyle(color: Colors.white54)),
              ]))
            : SingleChildScrollView(scrollDirection: Axis.horizontal, child: SingleChildScrollView(
                child: DataTable(
                  headingRowColor: WidgetStateProperty.all(Theme.of(context).colorScheme.surfaceContainerHighest),
                  dataRowMinHeight: 65, dataRowMaxHeight: 65, columnSpacing: 12,
                  columns: [
                    const DataColumn(label: Text('Period', style: TextStyle(fontWeight: FontWeight.bold))),
                    ...activeDays.map((d) => DataColumn(label: Row(children: [
                      Text(d, style: const TextStyle(fontWeight: FontWeight.bold)),
                      const SizedBox(width: 4),
                      InkWell(onTap: () => activeDays.length > 1 ? removeDay(d) : null,
                        child: Icon(Icons.close, size: 12, color: activeDays.length > 1 ? Colors.white24 : Colors.transparent)),
                    ]))),
                  ],
                  rows: List.generate(periods.length, (pi) {
                    final p = periods[pi];
                    final isBreak = p.isBreak;
                    return DataRow(
                      color: isBreak ? WidgetStateProperty.all(Colors.cyan.withOpacity(0.05)) : null,
                      cells: [
                        DataCell(GestureDetector(
                          onTap: () => editPeriodTime(pi),
                          onLongPress: () {
                            showModalBottomSheet(context: context, builder: (_) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
                              ListTile(leading: const Icon(Icons.access_time),
                                title: Text('Edit time of ${isBreak ? "Break" : "Period ${p.number}"}'),
                                onTap: () { Navigator.pop(context); editPeriodTime(pi); }),
                              ListTile(leading: const Icon(Icons.add_circle_outline, color: Colors.green),
                                title: const Text('Insert period/break after this'),
                                onTap: () { Navigator.pop(context); showInsertPeriodMenu(pi); }),
                              ListTile(leading: const Icon(Icons.delete_outline, color: Colors.red),
                                title: Text('Delete ${isBreak ? "Break" : "Period ${p.number}"}'),
                                onTap: () { Navigator.pop(context); deletePeriod(pi); }),
                            ])));
                          },
                          child: SizedBox(width: 115, child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Row(children: [
                              Text(isBreak ? '☕ Break' : 'Period ${p.number}',
                                style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: isBreak ? Colors.cyan : Colors.white70)),
                              const SizedBox(width: 4),
                              const Icon(Icons.edit, size: 10, color: Colors.white24),
                            ]),
                            Text(p.label, style: TextStyle(fontSize: 10, color: isBreak ? Colors.cyan.withOpacity(0.7) : Colors.white38)),
                          ])),
                        )),
                        ...activeDays.map((d) {
                          if (isBreak) return DataCell(Center(child: Text('— BREAK —', style: TextStyle(fontSize: 10, color: Colors.cyan))));
                          final key = '${d}_$pi';
                          final data = timetableData[key];
                          final subj = data != null ? subjects.where((s) => s.id == data.subjectId).firstOrNull : null;
                          return DataCell(GestureDetector(
                            onTap: () => openSlot(d, pi),
                            child: Container(
                              width: 130, height: 60,
                              decoration: subj != null
                                ? BoxDecoration(
                                    color: Color(subj.color).withOpacity(0.15),
                                    border: Border(left: BorderSide(color: Color(subj.color), width: 3)),
                                    borderRadius: BorderRadius.circular(4))
                                : BoxDecoration(
                                    borderRadius: BorderRadius.circular(4),
                                    border: Border.all(color: Colors.white10, width: 1)),
                              padding: const EdgeInsets.all(6),
                              child: subj != null
                                ? Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                                    Text(subj.name, maxLines: 1, overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(subj.color))),
                                    if ((data!.teacherOverride.isNotEmpty ? data.teacherOverride : subj.teacher).isNotEmpty)
                                      Text(data.teacherOverride.isNotEmpty ? data.teacherOverride : subj.teacher,
                                        maxLines: 1, overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 10, color: Colors.white54)),
                                    if (data.note.isNotEmpty)
                                      Text(data.note, maxLines: 1, overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 10, color: Colors.white38, fontStyle: FontStyle.italic)),
                                  ])
                                : const Center(child: Icon(Icons.add, color: Colors.white24, size: 20)),
                            ),
                          ));
                        }),
                      ],
                    );
                  }),
                ),
              )),
          ),
        ])),
      ]),
    );
  }

  // ════════════════════════════════════════════════════════════
  // ── HELPER WIDGETS ───────────────────────────────────────────
  // ════════════════════════════════════════════════════════════

  Color _progressColor(double pct) =>
    pct >= 80 ? Colors.green : pct >= 50 ? Colors.orange : Colors.red;

  Widget _autoChip(String label, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: color.withOpacity(0.1),
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: color.withOpacity(0.25))),
    child: Text(label, style: TextStyle(fontSize: 10, color: color, fontWeight: FontWeight.w600)),
  );

  Widget _totalHoursBubble(String label, String value, Color color) => Column(children: [
    Text(value, style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: color)),
    const SizedBox(height: 2),
    Text(label, style: const TextStyle(fontSize: 9, color: Colors.white38)),
  ]);

  Widget _statBubble(String label, String value, Color color) => Column(children: [
    Text(value, style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: color)),
    Text(label, style: const TextStyle(fontSize: 10, color: Colors.white38)),
  ]);

  Widget _inlineNumField(String label, int value, Function(int) onChange) {
    final ctrl = TextEditingController(text: value.toString());
    return Row(children: [
      Expanded(child: Text(label, style: const TextStyle(fontSize: 11, color: Colors.white54))),
      SizedBox(width: 56, child: TextField(
        controller: ctrl, keyboardType: TextInputType.number, textAlign: TextAlign.center,
        decoration: InputDecoration(
          isDense: true, contentPadding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(6))),
        onChanged: (v) { final n = int.tryParse(v); if (n != null && n > 0) onChange(n); },
      )),
    ]);
  }

  Widget _sectionLabel(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(text.toUpperCase(), style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, letterSpacing: 2, color: Colors.white54)),
  );

  Widget _timePicker(String label, TimeOfDay value, Function(TimeOfDay) onPick) =>
    ListTile(contentPadding: EdgeInsets.zero, dense: true,
      title: Text(label, style: const TextStyle(fontSize: 12)),
      trailing: TextButton(
        child: Text(value.format(context)),
        onPressed: () async { final t = await showTimePicker(context: context, initialTime: value); if (t != null) onPick(t); }),
    );

  Widget _dropdownRow(String label, int value, List<int> options, String suffix, Function(int) onChange) =>
    ListTile(contentPadding: EdgeInsets.zero, dense: true,
      title: Text(label, style: const TextStyle(fontSize: 12)),
      trailing: DropdownButton<int>(
        value: value,
        items: options.map((o) => DropdownMenuItem(value: o, child: Text('$o $suffix'))).toList(),
        onChanged: (v) { if (v != null) { setState(() => onChange(v)); buildPeriods(); } }),
    );

  Widget _numberField(String label, int value, Function(int) onChange) {
    final ctrl = TextEditingController(text: value.toString());
    return ListTile(contentPadding: EdgeInsets.zero, dense: true,
      title: Text(label, style: const TextStyle(fontSize: 12)),
      trailing: SizedBox(width: 60, child: TextField(
        controller: ctrl, keyboardType: TextInputType.number, textAlign: TextAlign.center,
        decoration: const InputDecoration(isDense: true, contentPadding: EdgeInsets.symmetric(vertical: 8, horizontal: 4)),
        onChanged: (v) { final n = int.tryParse(v); if (n != null && n > 0) { onChange(n); buildPeriods(); } },
        onSubmitted: (v) { final n = int.tryParse(v); if (n != null && n > 0) { setState(() => onChange(n)); buildPeriods(); } },
      )),
    );
  }
}
