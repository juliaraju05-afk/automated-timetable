class Subject {
  final String id;
  final String name;
  final String teacher;
  final int color;

  Subject({
    required this.id,
    required this.name,
    required this.teacher,
    required this.color,
  });
}

class SlotData {
  final String subjectId;
  final String teacherOverride;
  final String note;

  SlotData({
    required this.subjectId,
    this.teacherOverride = '',
    this.note = '',
  });
}