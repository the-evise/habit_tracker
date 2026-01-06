import 'dart:io';
import 'package:habit_core/habit_core.dart';
import 'package:habit_persistence_file/habit_persistence_file.dart';

// ── styling ───────────────────────────────────────────────────────────────────
const reset = '\x1B[0m';
const bold = '\x1B[1m';
const red = '\x1B[31m';
const green = '\x1B[32m';
const yellow = '\x1B[33m';
const blue = '\x1B[34m';
const cyan = '\x1B[36m';
const grey = '\x1B[90m';

Future<void> main(List<String> args) async {
  // repos → app → service
  final repos = FileRepositoryBundle(baseDirPath: 'data');
  await repos.init();

  final app = HabitApp(
    habits: repos.habits,
    diary: repos.diary,
    challenges: repos.challenges,
    settings: repos.settings,
    clock: SystemClock(),
  );
  final svc = app.tracker;

  // initial pull
  var habits = await svc.listHabits();

  stdout.writeln('--- Welcome to Habit Tracker ---');

  outer:
  while (true) {
    // 🔔 reminders (based on current list)
    final dueHabits = svc.dueRemindersSync(habits);
    if (dueHabits.isNotEmpty) {
      stdout.writeln('\n$bold$yellow🔔 Reminders:$reset');
      for (final h in dueHabits) {
        stdout.writeln("Don't forget to do $cyan${h.name}$reset today.");
        final s = h.streak;
        if (s > 1) {
          stdout.writeln(
              "$cyan🔥 You're on a ${s}-day streak. Keep it going!$reset");
        }
      }
    }

    // 🧾 list
    stdout.writeln('\n$bold== YOUR HABITS ==$reset');
    if (habits.isEmpty) {
      stdout.writeln('$yellow⚠️ No habits yet.$reset');
    } else {
      for (int i = 0; i < habits.length; i++) {
        final h = habits[i];
        final reminder = h.reminderTime != null
            ? '(Reminder: ${_pad(h.reminderTime!.hour)}:${_pad(h.reminderTime!.minute)})'
            : '';
        final left = '$i. $cyan${h.name}$reset (${h.difficulty.name})';
        final mid = h.reminderTime != null
            ? ' $yellow🔔 $reminder $grey-$reset'
            : ' $grey-$reset';
        final streak = ' 🔥 Streak: ${h.streak} day(s) $grey-$reset ';
        final done = h.isDoneToday
            ? '$green✅ Done Today$reset'
            : '$red❌ Not Done Yet$reset';
        stdout.writeln(left + mid + streak + done);
      }
    }

    // 🧩 completed challenges (check once per loop)
    final newlyCompleted = await svc.checkAndCompleteChallenges();
    if (newlyCompleted.isNotEmpty) {
      stdout.writeln('\n$bold$green🏁 Completed Challenges:$reset');
      for (final c in newlyCompleted) {
        stdout.writeln('✔️ ${c.title} (+${c.rewardXp} XP)');
      }
    }

    // 📋 menu
    stdout.writeln('\nChoose:');
    stdout.writeln('1. Mark/unmark habit done');
    stdout.writeln('2. Add new habit');
    stdout.writeln('3. Edit/delete habits');
    stdout.writeln('4. Edit Reminders');
    stdout.writeln('5. Diary & Notes');
    stdout.writeln('6. Export Weekly Summary to File');
    stdout.writeln('7. Show total XP');
    stdout.writeln('8. Challenges');
    stdout.writeln('9. Exit');

    final input = stdin.readLineSync();

    switch (input) {
      case '1':
        if (habits.isEmpty) {
          stdout
              .writeln('$yellow⚠️ No habits found. Let\'s add one now.$reset');
          habits = await _addHabitFlow(svc, habits, askDoneAfter: true);
        } else {
          habits = await _promptAndToggleHabit(svc, habits);
        }
        break;

      case '2':
        habits = await _addHabitFlow(svc, habits, askDoneAfter: true);
        break;

      case '3':
        habits = await _editDeleteFlow(svc, habits);
        break;

      case '4':
        habits = await _reminderFlow(svc, habits);
        break;

      case '5':
        await _diaryMenu(svc, habits);
        break;

      case '6':
        await _exportWeeklySummaryResult(svc);
        break;

      case '7':
        await _printXpSummary(svc);
        break;

      case '8':
        habits = await _challengeMenu(svc, habits);
        break;

      case '9':
        break outer;

      default:
        stdout.writeln('$yellow⚠️ Invalid option.$reset');
    }
  }

  stdout.writeln('Goodbye. ^^');
}

// ── flows ─────────────────────────────────────────────────────────────────────

Future<List<Habit>> _addHabitFlow(
  TrackerService svc,
  List<Habit> habits, {
  bool askDoneAfter = false,
}) async {
  stdout.write('Name: ');
  final name = stdin.readLineSync() ?? '';
  stdout.write('Difficulty (easy, medium, hard): ');
  final diffInput = stdin.readLineSync() ?? 'easy';
  final difficulty = _parseDifficulty(diffInput);

  // create and persist
  final h = Habit(name, difficulty);
  await svc.addHabit(h);

  // optional reminder
  stdout.writeln('Set a daily reminder time for this habit? (Y / N): ');
  final setReminder = stdin.readLineSync()?.trim().toLowerCase();
  if (setReminder == 'y' || setReminder == 'yes') {
    stdout.write('Enter hour (0-23): ');
    final hour = int.tryParse(stdin.readLineSync() ?? '');
    stdout.write('Enter minute (0-59): ');
    final minute = int.tryParse(stdin.readLineSync() ?? '');
    if (hour != null && minute != null) {
      final idx = (await svc.listHabits()).indexWhere((x) => x.name == name);
      if (idx >= 0) await svc.setReminderTime(idx, hour, minute);
      stdout.writeln('$green⏰ Reminder set for $hour:${_pad(minute)}.$reset');
    } else {
      stdout.writeln('$yellow⚠️ Invalid time input. Skipping reminder.$reset');
    }
  }

  stdout.writeln('😎 Habit added successfully.');
  habits = await svc.listHabits();

  if (askDoneAfter) {
    stdout.write('Have you done this habit today? (Y / N): ');
    final response = stdin.readLineSync()?.trim().toLowerCase();
    if (response == 'y' || response == 'yes') {
      final idx = habits.indexWhere((x) => x.name == name);
      if (idx >= 0) {
        await svc.markHabitDoneByIndex(idx);
        stdout.writeln('✅ Marked as done.');
        habits = await svc.listHabits();
      }
    } else {
      stdout.writeln('❌ Not marked.');
    }
  }
  return habits;
}

Future<List<Habit>> _promptAndToggleHabit(
    TrackerService svc, List<Habit> habits) async {
  stdout.write('Enter habit number to toggle today’s status: ');
  final index = int.tryParse(stdin.readLineSync() ?? '');

  if (index == null || index < 0 || index >= habits.length) {
    stdout.writeln('$yellow⚠️ Invalid habit number.$reset');
    return habits;
  }

  final habit = habits[index];
  if (habit.isDoneToday) {
    stdout.write('It\'s already done. Unmark it? (Y / N): ');
    final confirm = stdin.readLineSync()?.trim().toLowerCase();
    if (confirm == 'y' || confirm == 'yes') {
      await svc.unmarkHabitDoneByIndex(index);
      stdout.writeln('$red❌ Mark undone for today.$reset');
    } else {
      stdout.writeln('$yellow↪️ Keeping it as done.$reset');
    }
  } else {
    await _toggleHabitDone(svc, index);
  }

  return await svc.listHabits();
}

Future<void> _toggleHabitDone(TrackerService svc, int index) async {
  await svc.markHabitDoneByIndex(index);

  // optional note
  stdout.write('📝 Want to add a note for this habit today? (Y / N): ');
  final noteInput = stdin.readLineSync()?.trim().toLowerCase();
  if (noteInput == 'y' || noteInput == 'yes') {
    stdout.write('Enter your note: ');
    final note = stdin.readLineSync()?.trim() ?? '';
    final habits = await svc.listHabits();
    if (index >= 0 && index < habits.length) {
      await svc.addNoteForHabitToday(habits[index].name, note);
      stdout.writeln('✅ $green Note added.$reset');
    }
  }

  // feedback: XP
  await _printXpSummary(svc);
}

Future<List<Habit>> _reminderFlow(
    TrackerService svc, List<Habit> habits) async {
  if (habits.isEmpty) {
    stdout.writeln('$yellow⚠️ No habits to manage.$reset');
    return habits;
  }
  stdout.write('Enter habit number to manage its reminder: ');
  final index = int.tryParse(stdin.readLineSync() ?? '');
  if (index == null || index < 0 || index >= habits.length) {
    stdout.writeln('$yellow⚠️ Invalid habit index.$reset');
    return habits;
  }

  final habit = habits[index];
  stdout.writeln('Selected: ${habit.name}');
  final current = habit.reminderTime;
  stdout.writeln('\n${bold}Managing reminder for: $cyan${habit.name}$reset');
  if (current != null) {
    stdout.writeln(
        '⏰ Current reminder set at ${_pad(current.hour)}:${_pad(current.minute)}');
  } else {
    stdout.writeln('⏰ No reminder currently set.');
  }

  stdout.writeln('\nWhat do you want to do?');
  stdout.writeln('1. Set/Update reminder time');
  stdout.writeln('2. Remove reminder');
  stdout.writeln('3. Cancel');

  final choice = stdin.readLineSync();
  switch (choice) {
    case '1':
      stdout.write('Enter hour (0-23): ');
      final hour = int.tryParse(stdin.readLineSync() ?? '');
      stdout.write('Enter minute (0-59): ');
      final minute = int.tryParse(stdin.readLineSync() ?? '');
      if (hour != null && minute != null) {
        await svc.setReminderTime(index, hour, minute);
        stdout.writeln('$green✅ Reminder updated.$reset');
      } else {
        stdout.writeln('$yellow⚠️ Invalid time.$reset');
      }
      break;
    case '2':
      await svc.removeReminderTime(index);
      stdout.writeln('🔕 Reminder removed.');
      break;
    default:
      stdout.writeln('↪️ Cancelled.');
  }

  return await svc.listHabits();
}

Future<List<Habit>> _editDeleteFlow(
    TrackerService svc, List<Habit> habits) async {
  if (habits.isEmpty) {
    stdout.writeln('$yellow⚠️ No habits to edit/delete.$reset');
    return habits;
  }

  stdout.write('Enter habit index to edit/delete: ');
  final index = int.tryParse(stdin.readLineSync() ?? '');
  if (index == null || index < 0 || index >= habits.length) {
    stdout.writeln('$yellow⚠️ Invalid index.$reset');
    return habits;
  }

  final habit = habits[index];
  stdout.writeln('Selected: ${habit.name}');
  stdout.writeln('\nWhat do you want to do?');
  stdout.writeln('1. Edit habit');
  stdout.writeln('2. Remove habit');
  stdout.writeln('3. Cancel');

  final choice = stdin.readLineSync();
  switch (choice) {
    case '1':
      stdout.write('New name (leave empty to keep current): ');
      final name = stdin.readLineSync();
      stdout.write('New difficulty (easy/medium/hard): ');
      final diffInput = stdin.readLineSync() ?? habit.difficulty.name;
      final difficulty = _parseDifficulty(diffInput);

      final updated = Habit(
        (name == null || name.isEmpty) ? habit.name : name,
        difficulty,
        log: habit.completionLog,
        lastCompleted: habit.lastCompleted,
        reminderTime: habit.reminderTime,
      );

      // use index-based edit to preserve log/reminder
      await svc.editHabitByIndex(index, updated);
      stdout.writeln('✏️ Habit updated.');
      break;

    case '2':
      stdout.write(
          '$yellow⚠️ Are you sure you want to remove this habit? (Y/N): $reset');
      final confirm = stdin.readLineSync()?.trim().toLowerCase();
      if (confirm == 'y' || confirm == 'yes') {
        await svc.removeHabitByIndex(index);
        stdout.writeln('🗑️ Habit removed.');
      } else {
        stdout.writeln('❎ Cancelled.');
      }
      break;

    default:
      stdout.writeln('↪️ Cancelled.');
  }

  return await svc.listHabits();
}

Future<void> _diaryMenu(TrackerService svc, List<Habit> habits) async {
  while (true) {
    stdout.writeln('\n$bold💎 Diary Menu$reset');
    stdout.writeln("1. View today's notes");
    stdout.writeln('2. View notes by date');
    stdout.writeln("3. Edit today's note for a habit");
    stdout.writeln('4. Back to main menu');
    stdout.write('Choose an option: ');
    final choice = stdin.readLineSync();

    switch (choice) {
      case '1':
        _printNotesForDate(await svc.getNotesForDate(DateTime.now()));
        break;

      case '2':
        final date = _promptForDate();
        if (date != null) _printNotesForDate(await svc.getNotesForDate(date));
        break;

      case '3':
        if (habits.isEmpty) {
          stdout.writeln('$yellow⚠️ No habits found.$reset');
          break;
        }
        stdout.write('Enter habit number to edit note: ');
        final index = int.tryParse(stdin.readLineSync() ?? '');
        if (index == null || index < 0 || index >= habits.length) {
          stdout.writeln('$yellow⚠️ Invalid index.$reset');
          break;
        }
        final h = habits[index];
        if (!h.isDoneToday) {
          stdout.writeln(
              "$red❌ You can only add/edit notes for habits you've completed today.$reset");
          break;
        }
        stdout.write('Enter your new note for ${h.name}: ');
        final newNote = stdin.readLineSync()?.trim() ?? '';
        await svc.addNoteForHabitToday(h.name, newNote);
        stdout.writeln('$green✅ Note updated.$reset');
        break;

      case '4':
        return;

      default:
        stdout.writeln('$yellow⚠️ Invalid choice.$reset');
    }
  }
}

Future<void> _exportWeeklySummaryResult(TrackerService svc) async {
  try {
    final md = await svc.weeklySummaryMarkdown();
    final today = DateTime.now();
    final start = today.subtract(const Duration(days: 6));
    final filename =
        'weekly_summary_${today.year}-${_pad(today.month)}-${_pad(today.day)}_from_${start.year}-${_pad(start.month)}-${_pad(start.day)}.md';
    final file = File(filename);
    await file.create(recursive: true);
    await file.writeAsString(md);
    stdout.writeln('📤 Weekly summary exported successfully.');
  } catch (e) {
    stderr
        .writeln('There was an error trying to export the weekly summary: $e');
  }
}

Future<List<Challenge>> _listActiveChallenges(TrackerService svc) async {
  final all = await svc.listChallenges();
  return all.where((c) => !c.isCompleted).toList();
}

Future<List<Habit>> _challengeMenu(
    TrackerService svc, List<Habit> habits) async {
  while (true) {
    stdout.writeln('\n$bold🧩 Challenges Menu$reset');
    stdout.writeln('1. View current challenges');
    stdout.writeln('2. Create random challenges');
    stdout.writeln('3. Create a manual challenge');
    stdout.writeln('4. Back to main menu');
    stdout.write('Choose an option: ');

    final choice = stdin.readLineSync()?.trim();

    switch (choice) {
      case '1':
        final active = await _listActiveChallenges(svc);
        if (active.isEmpty) {
          stdout.writeln('$yellow⚠️ No active challenges.$reset');
          stdout.write('Generate one now? (Y/N): ');
          final confirm = stdin.readLineSync()?.trim().toLowerCase();
          if (confirm == 'y' || confirm == 'yes') {
            await svc.generateRandomChallenges(maxActive: 3);
            stdout.writeln('$green✅ Challenge(s) created.$reset');
          }
        } else {
          _printChallengeList(active);
        }
        break;

      case '2':
        await svc.generateRandomChallenges(maxActive: 3);
        stdout.writeln('$green✅ Random challenges created (max 3).$reset');
        break;

      case '3':
        await _manualChallengeFlow(svc, habits);
        break;

      case '4':
        return await svc.listHabits();

      default:
        stdout.writeln('$yellow⚠️ Invalid option.$reset');
    }
  }
}

Future<void> _manualChallengeFlow(
    TrackerService svc, List<Habit> habits) async {
  if ((await _listActiveChallenges(svc)).length >= 3) {
    stdout.writeln('$yellow⚠️ Max 3 active challenges allowed.$reset');
    return;
  }
  if (habits.isEmpty) {
    stdout.writeln('$yellow⚠️ No habits found. Add habits first.$reset');
    return;
  }

  stdout.writeln('\n$bold📂 Select Challenge Type:$reset');
  stdout.writeln('1. Streak Challenge');
  stdout.writeln('2. Count Challenge');
  stdout.writeln('3. Combo Challenge');
  stdout.write('Enter choice (1–3): ');
  final type = int.tryParse(stdin.readLineSync() ?? '');
  if (type == null || type < 1 || type > 3) {
    stdout.writeln('$yellow⚠️ Invalid challenge type.$reset');
    return;
  }

  final h1 = await _pickHabit(habits);
  if (h1 == null) return;

  switch (type) {
    case 1:
      stdout.write('Enter streak goal (2–14): ');
      final target = int.tryParse(stdin.readLineSync() ?? '');
      if (target == null || target < 2 || target > 14) {
        stdout.writeln('$yellow⚠️ Invalid streak.$reset');
        return;
      }
      stdout.write('Enter deadline in days (3–21): ');
      final duration = int.tryParse(stdin.readLineSync() ?? '');
      if (duration == null || duration < 3 || duration > 21) {
        stdout.writeln('$yellow⚠️ Invalid deadline.$reset');
        return;
      }
      await svc.generateManualStreakChallenge(h1,
          streak: target, durationDays: duration);
      stdout.writeln('$green✅ Challenge created successfully.$reset');
      break;

    case 2:
      stdout.write('Enter total count goal (3–20): ');
      final target = int.tryParse(stdin.readLineSync() ?? '');
      if (target == null || target < 3 || target > 20) {
        stdout.writeln('$yellow⚠️ Invalid count.$reset');
        return;
      }
      stdout.write('Enter deadline in days (3–21): ');
      final duration = int.tryParse(stdin.readLineSync() ?? '');
      if (duration == null || duration < 3 || duration > 21) {
        stdout.writeln('$yellow⚠️ Invalid deadline.$reset');
        return;
      }
      await svc.generateManualCountChallenge(h1,
          count: target, durationDays: duration);
      stdout.writeln('$green✅ Challenge created successfully.$reset');
      break;

    case 3:
      final others = habits.where((h) => h.name != h1.name).toList();
      final h2 = await _pickHabit(others);
      if (h2 == null) return;

      stdout.write('Enter combo streak (2–10): ');
      final target = int.tryParse(stdin.readLineSync() ?? '');
      if (target == null || target < 2 || target > 10) {
        stdout.writeln('$yellow⚠️ Invalid combo streak.$reset');
        return;
      }
      stdout.write('Enter deadline in days (3–21): ');
      final duration = int.tryParse(stdin.readLineSync() ?? '');
      if (duration == null || duration < 3 || duration > 21) {
        stdout.writeln('$yellow⚠️ Invalid deadline.$reset');
        return;
      }
      await svc.generateManualComboChallenge(h1, h2,
          comboDays: target, durationDays: duration);
      stdout.writeln('$green✅ Challenge created successfully.$reset');
      break;
  }
}

Future<Habit?> _pickHabit(List<Habit> habits) async {
  if (habits.isEmpty) return null;
  for (int i = 0; i < habits.length; i++) {
    stdout.writeln('$i. ${habits[i].name} (${habits[i].difficulty.name})');
  }
  stdout.write('Enter habit index: ');
  final input = stdin.readLineSync();
  final index = int.tryParse(input ?? '');
  if (index == null || index < 0 || index >= habits.length) {
    stdout.writeln('$yellow⚠️ Invalid selection.$reset');
    return null;
  }
  return habits[index];
}

// ── small utils ───────────────────────────────────────────────────────────────

void _printNotesForDate(Map<String, String> notes) {
  if (notes.isEmpty) {
    stdout.writeln('$grey📭 No notes found for that date.$reset');
    return;
  }
  stdout.writeln('$bold📅 Notes:$reset\n');
  for (final entry in notes.entries) {
    stdout.writeln('$cyan• ${entry.key}:$reset ${entry.value}');
  }
}

DateTime? _promptForDate() {
  stdout.write('Enter date (YYYY-MM-DD): ');
  final input = stdin.readLineSync();
  try {
    return DateTime.parse(input ?? '');
  } catch (_) {
    stdout.writeln('$yellow⚠️ Invalid date format.$reset');
    return null;
  }
}

Future<void> _printXpSummary(TrackerService svc) async {
  stdout.writeln('$bold🌟 Today XP Earned: $cyan${await svc.todayXp()}$reset');
  stdout
      .writeln('$bold🌟 Total XP Earned: $cyan${await svc.lifetimeXp()}$reset');
}

void _printChallengeList(List<Challenge> challenges) {
  stdout.writeln('\n$bold📌 Active Challenges:$reset');
  for (final c in challenges) {
    final status =
        c.isCompleted ? '$green✅ Completed$reset' : '$red⏳ Ongoing$reset';
    final typeInfo = switch (c) {
      StreakChallenge sc => 'Target: ${sc.requiredStreak}-day streak',
      CountChallenge cc => 'Target: ${cc.requiredCount} times',
      ComboChallenge kc => 'Target: ${kc.requiredComboDays} combo days',
      _ => ''
    };
    stdout.writeln(
      '- ${c.title} | Habit: ${c.habitName} | $typeInfo | '
      'Expires: ${c.expiresOn.toLocal().toIso8601String().split("T").first} | '
      'Reward: ${c.rewardXp} XP | $status',
    );
  }
}

String _pad(int v) => v.toString().padLeft(2, '0');

Difficulty _parseDifficulty(String input) {
  switch (input.toLowerCase()) {
    case 'medium':
      return Difficulty.medium;
    case 'hard':
      return Difficulty.hard;
    default:
      return Difficulty.easy;
  }
}
