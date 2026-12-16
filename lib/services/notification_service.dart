import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../controllers/lk_controller.dart';
import '../controllers/settings_controller.dart';
import '../models/report_work.dart';
import '../models/schedule_entity.dart';
import '../models/student_record.dart';
import 'lk/lk_contact_work_api.dart';
import 'lk/lk_grades_api.dart';
import 'lk/lk_report_work_api.dart';
import 'lk/lk_session.dart';
import 'academic_week.dart';
import 'app_prefs.dart';
import 'schedule_api.dart';
import 'schedule_changes.dart';

class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  final _plugin = FlutterLocalNotificationsPlugin();

  /// Инициализация запускается из main без await, поэтому каждый метод,
  /// которому нужен готовый плагин, сам её дожидается. Повторные вызовы
  /// переиспользуют тот же Future.
  Future<void>? _initFuture;

  static const _androidSmallIcon = 'ic_stat_omtech';

  static const _chTasks = 'ch_tasks';
  static const _chReports = 'ch_reports';
  static const _chGrades = 'ch_grades';
  static const _chSchedule = 'ch_schedule';

  /// Ключи выбранной группы — те же, что пишет `GroupController`.
  static const _keyGroupId = 'group_id';
  static const _keySubgroup = 'user_subgroup';

  /// Кэш старше этого не годится как «было»: за это время пользователь
  /// успел бы увидеть изменения сам, и уведомление о них — шум.
  static const _scheduleBaselineMaxAge = Duration(days: 3);

  static const _keyReportSnapshot = 'notif_report_snapshot';
  static const _keyGradesSnapshot = 'notif_grades_snapshot';
  static const _keyTasksSnapshot = 'notif_tasks_snapshot';
  static const _keyPermAsked = 'notif_perm_asked';
  static const _keyNextId = 'notif_next_id';

  /// Счётчик ID уведомлений. Живёт в prefs, а не в памяти: фоновый изолят
  /// стартует заново на каждый прогон и с памятным счётчиком каждый раз брал
  /// бы один и тот же id, затирая прошлое непрочитанное уведомление.
  /// Диапазон 100..999 по кругу — больше уведомлений в шторке и не держат.
  Future<int> _id() async {
    final prefs = appPrefs;
    final current = await prefs.getInt(_keyNextId) ?? 100;
    final next = current >= 999 ? 100 : current + 1;
    await prefs.setInt(_keyNextId, next);
    return current;
  }

  Future<void> init() => _initFuture ??= _doInit();

  Future<void> _doInit() async {
    const androidInit = AndroidInitializationSettings(_androidSmallIcon);
    const iosInit = DarwinInitializationSettings();
    await _plugin.initialize(
      settings: const InitializationSettings(android: androidInit, iOS: iosInit),
    );
  }

  Future<void> requestPermission() async {
    await init();
    final prefs = appPrefs;
    if (await prefs.getBool(_keyPermAsked) == true) return;
    await prefs.setBool(_keyPermAsked, true);

    await _plugin
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.requestNotificationsPermission();
    await _plugin
        .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin>()
        ?.requestPermissions(alert: true, badge: true, sound: true);
  }

  // ─────────────────────── show helpers ───────────────────────

  /// Категория канала — по ней читаем пользовательский флаг. Проверка живёт
  /// именно здесь: так её соблюдает и фоновый изолят, а сами проверки при
  /// выключенных уведомлениях продолжают обновлять свои baseline'ы — иначе
  /// после повторного включения прилетела бы пачка устаревших сообщений.
  static NotifCategory _categoryOf(String channelId) => switch (channelId) {
        _chReports => NotifCategory.reports,
        _chGrades => NotifCategory.grades,
        _chSchedule => NotifCategory.schedule,
        _ => NotifCategory.tasks,
      };

  Future<void> _show(
    String title,
    String body,
    String channelId,
    String channelName, {
    bool respectPrefs = true,
  }) async {
    if (respectPrefs) {
      final prefs = appPrefs;
      final key = SettingsController.prefKeyFor(_categoryOf(channelId));
      if (await prefs.getBool(key) == false) return;
    }
    await init();
    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        channelId,
        channelName,
        importance: channelId == _chGrades
            ? Importance.defaultImportance
            : Importance.high,
        priority: Priority.high,
        icon: _androidSmallIcon,
      ),
      iOS: const DarwinNotificationDetails(),
    );
    await _plugin.show(
      id: await _id(),
      title: title,
      body: body,
      notificationDetails: details,
    );
  }

  // ─────────────────────── checks ─────────────────────────────

  Future<void> checkAll(LkController lk) async {
    if (!lk.isConnected) return;
    await Future.wait([
      checkContactWork(lk),
      checkReportWorks(lk),
      checkGrades(lk),
    ]);
  }

  /// Фоновая проверка из изолята WorkManager. Принимает уже залогиненную сессию,
  /// сам создаёт три API и переиспользует ту же логику, что и foreground-режим.
  Future<void> runBackgroundChecks(LkSession session) async {
    final contactWorkApi = LkContactWorkApi(session);
    final reportWorkApi = LkReportWorkApi(session);
    final gradesApi = LkGradesApi(session);

    // Для контактных работ и отчётов нужен свежий список с сервера,
    // потому что мы сравниваем с сохранённым baseline'ом.
    // Оценки сравниваются по числу в кэше → нужно его обновить.
    try {
      await contactWorkApi.fetchDisciplinesFresh();
    } catch (_) {}
    try {
      await reportWorkApi.fetchFresh();
    } catch (_) {}
    try {
      await gradesApi.fetchFresh();
    } catch (_) {}

    await Future.wait([
      _checkContactWorkApi(contactWorkApi),
      _checkReportWorksApi(reportWorkApi),
      _checkGradesApi(gradesApi),
    ]);
  }

  /// Проверяет новые задания в контактной работе.
  ///
  /// Baseline у уведомлений свой, отдельный от `calcNewCount`: тот обнуляется
  /// только когда пользователь откроет дисциплину, и на нём проверка слала бы
  /// одно и то же «+1» каждый час. Значок «+N» в списке работ при этом должен
  /// остаться, поэтому чужой baseline мы не трогаем.
  Future<void> checkContactWork(LkController lk) =>
      _checkContactWorkApi(lk.contactWorkApi);

  Future<void> _checkContactWorkApi(LkContactWorkApi api) async {
    try {
      final disciplines = await api.readDisciplinesCache();
      if (disciplines == null || disciplines.isEmpty) return;

      final prefs = appPrefs;
      final raw = await prefs.getString(_keyTasksSnapshot);
      final current = {
        for (final d in disciplines)
          if (d.id != null) d.id!: d.taskCount
      };

      // Первый запуск — только фиксируем baseline, иначе прилетит пачка
      // уведомлений обо всех заданиях за семестр.
      if (raw == null) {
        await prefs.setString(_keyTasksSnapshot, jsonEncode(current));
        return;
      }

      final snapshot = (jsonDecode(raw) as Map).map(
        (k, v) => MapEntry(k.toString(), (v as num).toInt()),
      );

      final updates = <String>[];
      for (final d in disciplines) {
        final id = d.id;
        if (id == null) continue;
        final prev = snapshot[id];
        if (prev == null) continue; // новая дисциплина — не новое задание
        final diff = d.taskCount - prev;
        if (diff > 0) updates.add('${d.discipline}: +$diff');
      }

      // Baseline двигаем всегда, даже если уведомление не показали:
      // иначе следующий час принесёт то же самое ещё раз.
      await prefs.setString(_keyTasksSnapshot, jsonEncode(current));

      if (updates.isEmpty) return;

      if (updates.length == 1) {
        await _show(
          '📚 Вставай, есть задание!',
          '${updates.first} — само себя не сделает',
          _chTasks,
          'Контактная работа',
        );
      } else {
        await _show(
          '📚 Задания копятся (${updates.length} предм.)',
          updates.join(' • '),
          _chTasks,
          'Контактная работа',
        );
      }
    } catch (_) {
      // Фоновая проверка — игнорируем сетевые ошибки.
    }
  }

  /// Проверяет изменение статуса отчётных работ.
  Future<void> checkReportWorks(LkController lk) =>
      _checkReportWorksApi(lk.reportWorkApi);

  Future<void> _checkReportWorksApi(LkReportWorkApi api) async {
    try {
      final result = await api.readCache();
      if (result == null) return;

      final prefs = appPrefs;
      final raw = await prefs.getString(_keyReportSnapshot);

      // Первый запуск — просто фиксируем baseline.
      if (raw == null) {
        await _saveReportSnapshot(prefs, result.otherWorks);
        return;
      }

      final snapshot = Map<String, String>.from(
        jsonDecode(raw) as Map,
      );

      for (final work in result.otherWorks) {
        final prev = snapshot[work.fileId];
        final curr = work.status.name;
        if (prev == ReportWorkStatus.pending.name && curr != prev) {
          if (work.status == ReportWorkStatus.accepted) {
            await _show(
              '🎉 Ура, приняли!',
              '«${work.title}» — зачтено, можно выдохнуть',
              _chReports,
              'Отчётные работы',
            );
          } else if (work.status == ReportWorkStatus.rejected) {
            await _show(
              '😬 Надо доработать',
              '«${work.title}» — вернули на правки',
              _chReports,
              'Отчётные работы',
            );
          }
        }
      }

      await _saveReportSnapshot(prefs, result.otherWorks);
    } catch (_) {}
  }

  Future<void> _saveReportSnapshot(
      SharedPreferencesAsync prefs, List<ReportWork> works) async {
    final map = {for (final w in works) w.fileId: w.status.name};
    await prefs.setString(_keyReportSnapshot, jsonEncode(map));
  }

  /// Проверяет появление новых оценок.
  Future<void> checkGrades(LkController lk) =>
      _checkGradesApi(lk.gradesApi);

  Future<void> _checkGradesApi(LkGradesApi api) async {
    try {
      final record = await api.readCache();
      if (record == null) return;

      final prefs = appPrefs;
      final raw = await prefs.getString(_keyGradesSnapshot);

      if (raw == null) {
        await _saveGradesSnapshot(prefs, record.panels
            .map((p) => MapEntry(p.number, _gradeCount(p)))
            .toList());
        return;
      }

      final snapshot = Map<String, int>.from(
        (jsonDecode(raw) as Map).map(
          (k, v) => MapEntry(k.toString(), (v as num).toInt()),
        ),
      );

      for (final panel in record.panels) {
        final prev = snapshot[panel.number.toString()];
        final curr = _gradeCount(panel);
        if (prev != null && curr > prev) {
          await _show(
            '👀 Смотри, оценки пришли',
            '${panel.number} семестр — загляни, пока не поздно',
            _chGrades,
            'Оценки',
          );
        }
      }

      await _saveGradesSnapshot(prefs,
          record.panels.map((p) => MapEntry(p.number, _gradeCount(p))).toList());
    } catch (_) {}
  }

  /// Изменения расписания своей группы на этой и следующей неделе. Сеть
  /// дёргается всегда, поэтому эта же проверка заранее кладёт в кэш
  /// следующую неделю — расписание открывается и без интернета.
  /// ЛК не нужен: API расписания открытое.
  Future<void> checkScheduleChanges() async {
    try {
      final groupId = await appPrefs.getInt(_keyGroupId);
      if (groupId == null) return;
      final subgroup = await appPrefs.getInt(_keySubgroup);
      final now = DateTime.now();
      final changes = <ScheduleDayChange>[];

      for (final weekStart in [mondayOf(now), mondayOf(now).add(const Duration(days: 7))]) {
        // Тот же диапазон Пн–Вс, что у экранов, — один ключ кэша на всех.
        final week = await ScheduleApi.instance.refresh(
          type: EntityType.group,
          id: groupId,
          start: weekStart,
          finish: weekStart.add(const Duration(days: 6)),
        );
        final before = week.before;
        if (before == null ||
            now.difference(before.savedAt) > _scheduleBaselineMaxAge) {
          continue;
        }
        final old = ScheduleApi.parseRaw(before.rawJson);
        // Пустая неделя с одной стороны — скорее сбой API или каникулы, чем
        // отмена всех пар разом; уведомлять об этом не будем.
        if (old.isEmpty || week.after.isEmpty) continue;
        changes.addAll(diffSchedule(old, week.after, from: now, subgroup: subgroup));
      }

      if (changes.isEmpty) return;
      await _show(
        '📅 Расписание изменилось',
        describeScheduleChanges(changes),
        _chSchedule,
        'Расписание',
      );
    } catch (e) {
      debugPrint('[Notif] проверка расписания: $e');
    }
  }

  int _gradeCount(SemesterPanel panel) =>
      panel.sections.expand((s) => s.grades).length;

  Future<void> _saveGradesSnapshot(
      SharedPreferencesAsync prefs, List<MapEntry<int, int>> entries) async {
    final map = {for (final e in entries) '${e.key}': e.value};
    await prefs.setString(_keyGradesSnapshot, jsonEncode(map));
  }

  // ─────────────────────── test methods ───────────────────────

  // Тестовые уведомления игнорируют флаги категорий: пользователь просит
  // показать конкретное сообщение прямо сейчас и ждёт, что оно придёт.

  Future<void> testTask() => _show(
        '📚 Вставай, есть задание!',
        'Математика: +1 — само себя не сделает',
        _chTasks,
        'Контактная работа',
        respectPrefs: false,
      );

  Future<void> testReportAccepted() => _show(
        '🎉 Ура, приняли!',
        '«Лабораторная работа №3» — зачтено, можно выдохнуть',
        _chReports,
        'Отчётные работы',
        respectPrefs: false,
      );

  Future<void> testReportRejected() => _show(
        '😬 Надо доработать',
        '«Курсовая работа» — вернули на правки',
        _chReports,
        'Отчётные работы',
        respectPrefs: false,
      );

  Future<void> testSchedule() => _show(
        '📅 Расписание изменилось',
        'чт 15.10 — отменено: Физика 09:40; добавлено: Физика 13:15',
        _chSchedule,
        'Расписание',
        respectPrefs: false,
      );

  Future<void> testGrade() => _show(
        '👀 Смотри, оценки пришли',
        '6 семестр — загляни, пока не поздно',
        _chGrades,
        'Оценки',
        respectPrefs: false,
      );
}
