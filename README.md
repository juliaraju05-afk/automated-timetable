# 📅 Timetable Generator
### A Flutter Academic Schedule Management App

> Build, manage, and validate school timetables — with smart auto-distribution and conflict detection.



## 📱 Features

- **Visual Timetable Grid** — Click any cell to assign subjects across days and periods
- **Multi-Timetable Support** — Manage multiple classes (Class A, Class B, etc.) simultaneously
- **Smart Auto Distribute** — Syllabus-aware auto-fill respecting daily limits and subject targets
- **Schedule Issue Detection** — Detect teacher conflicts, overloads, and syllabus gaps automatically
- **Syllabus Tracking** — Track completion progress per subject with segmented progress bars
- **Period Manager** — Drag-and-drop reorder periods and breaks with custom time editing
- **Teacher Timetable View** — See any teacher's personal schedule to avoid double-booking
- **Flexible Day & Period Config** — Set custom start/end times, period durations, and break intervals
- **Dark Theme UI** — Clean Material 3 dark interface built for focus

---

## 🚀 Getting Started

### Prerequisites

- [Flutter SDK](https://docs.flutter.dev/get-started/install) **3.10.0 or higher**
- Dart **3.10.0+** (bundled with Flutter)
- Android Studio / VS Code with Flutter extension
- Android/iOS emulator, physical device, or browser

### Installation

1. **Clone the repository**
   ```bash
   git clone https://github.com/your-username/timetable.git
   cd timetable
   ```

2. **Install dependencies**
   ```bash
   flutter pub get
   ```

3. **Run the app**
   ```bash
   flutter run
   ```

---

## 🗂️ Project Structure

```
timetable/
├── lib/
│   ├── main.dart              # App entry point & root widget
│   ├── timetable_screen.dart  # Main screen, all logic & UI
│   ├── models.dart            # Subject & SlotData models
│   └── slot_dialog.dart       # Slot assignment dialog
├── pubspec.yaml               # Dependencies & SDK config
├── android/                   # Android platform files
├── ios/                       # iOS platform files
└── web/                       # Web platform files
```

---

## ⚙️ How It Works

### Smart Auto Distribute
Fills the timetable by respecting:
- Syllabus hours/week targets per subject
- Max hours per day limit
- No back-to-back same subject
- Most-behind subjects get priority

### Schedule Issue Detection
Automatically detects:
- 🔴 Weekly/daily overloads
- 🔴 Teacher double-booking conflicts
- 🟡 Unscheduled subjects
- 🟡 Low syllabus coverage warnings

---

## 📦 Dependencies

| Package | Purpose |
|---------|---------|
| `flutter` (SDK) | UI framework |
| `dart:math` | Random generation for auto-fill |

> No external packages required — runs entirely with Flutter built-ins.

---

## 🛠️ Troubleshooting

**`pubspec.yaml` has no SDK constraint**
```yaml
environment:
  sdk: '^3.10.0'
```

**Auto distribute does nothing**
> Add at least one subject in the Settings tab first.

**Build web fails**
```bash
flutter clean
flutter pub get
flutter build web
```

---

## 🔮 Roadmap

- [ ] Export timetable as PDF / Excel
- [ ] Import subjects from CSV
- [ ] Drag-and-drop slots in the grid
- [ ] Room/classroom assignment
- [ ] Light mode support
- [ ] Cloud sync via Firebase
- [ ] Print-ready timetable view

---

## 📄 License

This project is licensed under the MIT License — see the [LICENSE](LICENSE) file for details.

---
