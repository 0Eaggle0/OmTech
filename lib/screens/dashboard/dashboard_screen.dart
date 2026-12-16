import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../controllers/app_nav_controller.dart';
import '../../controllers/group_controller.dart';
import '../../controllers/lk_controller.dart';
import '../../l10n/app_localizations.dart';
import '../../models/news_item.dart';
import '../../models/schedule_entity.dart';
import '../../models/schedule_event.dart';
import '../../services/academic_week.dart';
import '../../services/app_routes.dart';
import '../../services/avatar_store.dart';
import '../../services/grades_summary.dart';
import '../../services/news_service.dart';
import '../../services/schedule_api.dart';
import '../../services/weather_service.dart';
import '../../theme/app_glass.dart';
import '../../theme/winter_palette.dart';
import '../../widgets/winter_decorations.dart';
import '../../theme/app_metrics.dart';
import '../../widgets/animated_mesh_background.dart';
import '../../widgets/glass_surface.dart';
import '../../widgets/lesson_card.dart';
import '../../widgets/lesson_detail_sheet.dart';
import '../../widgets/news_carousel.dart';
import '../../widgets/section_header.dart';
import '../../widgets/shimmer_placeholder.dart';
import '../../widgets/tilt_card.dart';
import '../grades/grades_screen.dart';
import '../news/news_detail_screen.dart';
import '../search/search_screen.dart';
import '../../services/app_prefs.dart';

class DashboardScreen extends StatefulWidget {
  final ValueChanged<int> onOpenTab;

  const DashboardScreen({super.key, required this.onOpenTab});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final _scheduleApi = ScheduleApi.instance;
  final _newsService = NewsService();
  final _weatherService = WeatherService();

  late Future<List<NewsItem>> _newsFuture;
  late Future<WeatherInfo?> _weatherFuture;
  List<ScheduleEvent> _thisWeek = const [];
  List<ScheduleEvent> _nextWeek = const [];
  bool _scheduleLoading = false;
  int? _loadedGroupId;
  String _firstName = '';
  LkStatus? _lastLkStatus;
  bool _lkSummaryRequested = false;
  double? _gpa;

  @override
  void initState() {
    super.initState();
    _newsFuture = _newsService.fetchNews();
    // Уходит в сеть уже после первого кадра — не задерживает запуск и
    // не мешает, если запрос упадёт: строка погоды просто не появится.
    _weatherFuture = _weatherService.fetch();
    _loadUserName();
    AvatarStore.load();
  }

  Future<void> _loadUserName() async {
    final prefs = appPrefs;
    // Новый формат: отдельное поле имени.
    final firstName = await prefs.getString('user_first_name') ?? '';
    if (firstName.isNotEmpty) {
      if (mounted) {
        setState(() {
          _firstName = firstName;
        });
      }
      return;
    }
    // Легаси: user_name.
    // Формат из ЛК: «РОГОЗА Владислав Юрьевич» — первое слово CAPS = фамилия,
    // имя на второй позиции. Ручной ввод обычно начинается с имени.
    final saved = await prefs.getString('user_name') ?? '';
    if (saved.isNotEmpty) {
      final parts = saved.trim().split(' ');
      final name = parts.length >= 2
          ? parts[1]
          : (parts.isNotEmpty ? parts[0] : '');
      // Авто-мигрируем: сохраняем имя в новый ключ чтобы следующий запуск был быстрее.
      if (name.isNotEmpty) {
        await prefs.setString('user_first_name', name);
      }
      if (!mounted) return;
      setState(() {
        _firstName = name;
      });
      return;
    }
    // Нет сохранённого — пробуем из ЛК.
    if (!mounted) return;
    final lk = context.read<LkController>();
    final lkName = lk.profile?.fullName ?? '';
    if (lkName.isNotEmpty) {
      final parts = lkName.trim().split(' ');
      // Формат ЛК: Фамилия Имя Отчество → берём parts[1].
      final name = parts.length >= 2 ? parts[1] : parts.first;
      await prefs.setString('user_first_name', name);
      if (!mounted) return;
      setState(() {
        _firstName = name;
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final group = context.watch<GroupController>().group;
    if (group != null && group.id != _loadedGroupId) {
      _loadedGroupId = group.id;
      _loadSchedule(group.id);
    }
    // Подхватываем имя из ЛК когда авто-логин завершается.
    final lk = context.watch<LkController>();
    if (_lastLkStatus != lk.status) {
      final wasConnected = _lastLkStatus == LkStatus.connected;
      _lastLkStatus = lk.status;
      if (lk.isConnected && _firstName.isEmpty) {
        final lkName = lk.profile?.fullName ?? '';
        if (lkName.isNotEmpty) {
          final parts = lkName.trim().split(' ');
          setState(() {
            _firstName = parts.length >= 2 ? parts[1] : parts.first;
          });
        }
        // Автозаполнение группы из ЛК.
        lk.autoFillGroupIfNeeded(context.read<GroupController>());
      }
      // Кэш сводки (GPA, счётчики) читаем и сразу после входа, и один раз
      // при первом построении экрана — он локальный, сети не трогает.
      if (lk.isConnected && !wasConnected) _loadLkSummary(lk);
    }
    if (!_lkSummaryRequested) {
      _lkSummaryRequested = true;
      _loadLkSummary(lk);
    }
  }

  /// Только кэш — GPA на плитке не должен ждать сеть.
  Future<void> _loadLkSummary(LkController lk) async {
    final record = await lk.gradesApi.readCache();
    if (!mounted) return;
    setState(() {
      _gpa = record == null ? null : calcGpa(record);
    });
  }

  /// Границы недели те же, что у экрана расписания, — значит тот же ключ
  /// кэша и один сетевой запрос на двоих. Следующую неделю трогаем, только
  /// если до конца текущей пар уже не осталось.
  Future<void> _loadSchedule(int groupId) async {
    setState(() {
      _thisWeek = const [];
      _nextWeek = const [];
      _scheduleLoading = true;
    });

    final monday = mondayOf(DateTime.now());
    try {
      await _consumeWeek(groupId, monday, (events) => _thisWeek = events);

      if (!mounted || groupId != _loadedGroupId) return;
      if (!_hasUpcoming(_thisWeek)) {
        await _consumeWeek(
          groupId,
          monday.add(const Duration(days: 7)),
          (events) => _nextWeek = events,
        );
      }
    } finally {
      // Снимаем шиммер в finally: любой ранний выход (устаревший groupId,
      // размонтирование, ошибка сети) иначе оставляет его навсегда.
      if (mounted && groupId == _loadedGroupId) {
        setState(() => _scheduleLoading = false);
      }
    }
  }

  Future<void> _consumeWeek(
    int groupId,
    DateTime monday,
    void Function(List<ScheduleEvent>) assign,
  ) async {
    final stream = _scheduleApi.watchSchedule(
      type: EntityType.group,
      id: groupId,
      start: monday,
      finish: monday.add(const Duration(days: 6)),
    );
    try {
      await for (final snapshot in stream) {
        if (!mounted || groupId != _loadedGroupId) return;
        setState(() => assign(snapshot.events));
      }
    } catch (_) {
      // Ни сети, ни кэша — блок «ближайшая пара» просто останется пустым.
    }
  }

  bool _hasUpcoming(List<ScheduleEvent> events) {
    final now = DateTime.now();
    final subgroup = context.read<GroupController>().subgroup;
    return events.any(
      (e) =>
          e.visibleTo(subgroup) && _parseTime(e.date, e.endLesson).isAfter(now),
    );
  }

  /// Имя из ЛК, пока его нет — нейтральное «Студент» на языке интерфейса.
  String _greetingName(AppLocalizations l) =>
      _firstName.isNotEmpty ? _firstName : l.dashboardStudent;

  /// Пары обеих недель, отфильтрованные по выбранной подгруппе. Подгруппа
  /// одна на всё приложение ([GroupController]), поэтому «ближайшая пара» и
  /// счётчик на главной показывают ровно то же, что экран расписания.
  /// Фильтруем при чтении, а не при загрузке: смена подгруппы не должна
  /// заново дёргать сеть.
  List<ScheduleEvent> get _visibleEvents {
    final subgroup = context.read<GroupController>().subgroup;
    final all = [..._thisWeek, ..._nextWeek];
    if (subgroup == null) return all;
    return all.where((e) => e.visibleTo(subgroup)).toList();
  }

  int get _lessonsToday {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return _visibleEvents
        .where(
          (e) =>
              e.date.year == today.year &&
              e.date.month == today.month &&
              e.date.day == today.day,
        )
        .length;
  }

  void _openSearch() {
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const SearchScreen()));
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final winter = context.glass.isWinter;
    return Scaffold(
      backgroundColor: winter ? Colors.transparent : null,
      body: AnimatedMeshBackground(
        child: SafeArea(
          // Низ не отрезаем: список уходит под плавающую панель.
          bottom: false,
          child: ListView(
            padding: EdgeInsets.only(
              top: winter ? 20 : 8,
              bottom: navBottomPadding(context),
            ),
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: _header(context, l).animate().fadeIn(duration: 300.ms),
              ),
              const SizedBox(height: 12),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: _greeting(context, l)
                    .animate(delay: 40.ms)
                    .fadeIn(duration: 350.ms)
                    .slideY(begin: -0.04, curve: Curves.easeOut),
              ),
              const SizedBox(height: 16),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: _nextLessonSection(context, l)
                    .animate(delay: 80.ms)
                    .fadeIn(duration: 300.ms)
                    .slideY(begin: 0.04, curve: Curves.easeOut),
              ),
              const SizedBox(height: 20),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: _tiles(
                  context,
                  l,
                ).animate(delay: 140.ms).fadeIn(duration: 300.ms),
              ),
              const SizedBox(height: 20),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: SectionHeader(
                  title: l.dashboardNews,
                  actionLabel: l.dashboardAllNews,
                  onAction: () => widget.onOpenTab(2),
                ).animate(delay: 180.ms).fadeIn(duration: 300.ms),
              ),
              const SizedBox(height: 8),
              _newsPreview(
                context,
              ).animate(delay: 220.ms).fadeIn(duration: 300.ms),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header(BuildContext context, AppLocalizations l) {
    final theme = Theme.of(context);
    final glass = context.glass;
    final name = _greetingName(l);
    final initial = name.isNotEmpty ? name[0].toUpperCase() : 'O';

    return Row(
      children: [
        GestureDetector(
          onTap: () => widget.onOpenTab(4),
          child: ValueListenableBuilder<String?>(
            valueListenable: AvatarStore.path,
            builder: (context, path, _) {
              final file = path != null ? File(path) : null;
              final hasAvatar = file != null && file.existsSync();
              final avatar = CircleAvatar(
                radius: 19,
                backgroundColor: glass.tint(theme.colorScheme.primary),
                backgroundImage: hasAvatar ? FileImage(file) : null,
                child: hasAvatar
                    ? null
                    : Text(
                        initial,
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: theme.colorScheme.primary,
                        ),
                      ),
              );
              return glass.isWinter ? WinterAvatarRing(child: avatar) : avatar;
            },
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l.appTitle, style: theme.textTheme.titleMedium),
              Text(
                l.dashboardSubtitle,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: glass.textMuted,
                ),
              ),
            ],
          ),
        ),
        IconButton(
          onPressed: _openSearch,
          icon: const Icon(Icons.search),
          style: IconButton.styleFrom(
            backgroundColor: glass.elevatedFill,
            shape: const CircleBorder(),
          ),
        ),
      ],
    );
  }

  Widget _greeting(BuildContext context, AppLocalizations l) {
    final theme = Theme.of(context);
    final glass = context.glass;
    final group = context.watch<GroupController>().group;
    final locale = Localizations.localeOf(context).languageCode;
    final dateStr = _capitalize(
      DateFormat('EEEE, d MMMM', locale).format(DateTime.now()),
    );
    final week = academicWeekOf(DateTime.now());
    final weekLabel = week.isOdd ? l.dashboardWeekOdd : l.dashboardWeekEven;
    final lessonsToday = _lessonsToday;

    final winter = glass.isWinter;
    final meta = winter
        ? Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _chip(dateStr, winter: true, icon: Icons.ac_unit),
              _chip('$weekLabel (${week.number})', winter: true, gold: true),
            ],
          )
        : Row(
            children: [
              _chip(dateStr),
              const SizedBox(width: 8),
              _chip('$weekLabel (${week.number})'),
            ],
          );
    return GestureDetector(
      onTap: () => widget.onOpenTab(4),
      child: GlassSurface(
        radius: 24,
        blur: winter ? 0 : 18,
        border: winter,
        gradient: glass.accentGradient,
        child: Stack(
          children: [
            if (winter) const Positioned.fill(child: WinterHeroDecoration()),
            if (winter) const Positioned.fill(child: WinterCardSnow()),
            Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  meta,
                  const SizedBox(height: 12),
                  Text(
                    l.dashboardHello(_greetingName(l)),
                    style: theme.textTheme.headlineSmall?.copyWith(
                      color: winter ? WinterPalette.snow : Colors.white,
                      fontSize: winter ? 27 : null,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    group != null
                        ? 'Группа ${group.label}'
                        : l.dashboardNoGroup,
                    style: const TextStyle(color: Colors.white70, fontSize: 14),
                  ),
                  if (group == null) ...[
                    const SizedBox(height: 12),
                    GestureDetector(
                      onTap: () => widget.onOpenTab(1),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          l.dashboardSelectGroup,
                          style: TextStyle(
                            color: winter
                                ? WinterPalette.deepNight
                                : const Color(0xFF6C5CE7),
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ),
                  ],
                  const Divider(color: Colors.white24, height: 24),
                  Row(
                    children: [
                      Expanded(child: _weatherLine(context)),
                      Flexible(
                        child: Text(
                          lessonsToday > 0
                              ? l.dashboardLessonsToday(lessonsToday)
                              : l.dashboardNoLessonsToday,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: Colors.white70,
                          ),
                          textAlign: TextAlign.end,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _chip(
    String text, {
    bool winter = false,
    bool gold = false,
    IconData? icon,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: winter
            ? WinterPalette.deepNight.withValues(alpha: 0.5)
            : Colors.white.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(20),
        border: winter
            ? Border.all(color: WinterPalette.snow.withValues(alpha: 0.20))
            : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, color: WinterPalette.frost, size: 13),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              text,
              style: TextStyle(
                color: gold ? WinterPalette.gold : Colors.white,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _weatherLine(BuildContext context) {
    return FutureBuilder<WeatherInfo?>(
      future: _weatherFuture,
      builder: (context, snapshot) {
        final info = snapshot.data;
        // Нет данных — сети/кэша не было: строка молча не рисуется.
        if (info == null) return const SizedBox.shrink();
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(info.icon, size: 15, color: Colors.white70),
            const SizedBox(width: 4),
            Text(
              '${info.tempC.round()}°C · Омск',
              style: const TextStyle(color: Colors.white70, fontSize: 12),
            ),
          ],
        );
      },
    );
  }

  Widget _nextLessonSection(BuildContext context, AppLocalizations l) {
    if (_loadedGroupId == null) {
      return _hintCard(context, l.dashboardNoGroup);
    }
    if (_scheduleLoading && _thisWeek.isEmpty && _nextWeek.isEmpty) {
      return const ShimmerGreeting();
    }
    final next = _findNextOrCurrent(_visibleEvents);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
          title: l.dashboardNextLesson,
          actionLabel: l.navSchedule,
          onAction: () => widget.onOpenTab(1),
        ),
        const SizedBox(height: 8),
        if (next == null)
          _hintCard(context, l.dashboardNoNextLesson)
        else
          LessonCard(
            event: next,
            ownGroup: context.read<GroupController>().group?.label,
            onTap: () => LessonDetailSheet.show(context, next),
          ),
      ],
    );
  }

  /// Сначала ищет текущую пару (идёт прямо сейчас), затем ближайшую.
  ScheduleEvent? _findNextOrCurrent(List<ScheduleEvent> events) {
    final now = DateTime.now();
    // 1) Пара, идущая прямо сейчас.
    for (final e in events) {
      final begin = _parseTime(e.date, e.beginLesson);
      final end = _parseTime(e.date, e.endLesson);
      if (!now.isBefore(begin) && now.isBefore(end)) return e;
    }
    // 2) Следующая предстоящая пара.
    for (final e in events) {
      final begin = _parseTime(e.date, e.beginLesson);
      if (begin.isAfter(now)) return e;
    }
    return events.isNotEmpty ? events.first : null;
  }

  DateTime _parseTime(DateTime date, String hhmm) {
    final parts = hhmm.split(':');
    if (parts.length < 2) return date;
    final h = int.tryParse(parts[0]) ?? 0;
    final m = int.tryParse(parts[1]) ?? 0;
    return DateTime(date.year, date.month, date.day, h, m);
  }

  Widget _tiles(BuildContext context, AppLocalizations l) {
    return LayoutBuilder(
      builder: (_, constraints) {
        final w = (constraints.maxWidth - 20) / 3;
        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: w,
                child: TiltCard(
                  child: _Tile(
                    icon: Icons.grade_outlined,
                    winterTone: WinterPalette.blue,
                    winterAccent: WinterPalette.gold,
                    label: l.dashboardGrades,
                    caption: _gpa == null
                        ? null
                        : l.dashboardGpaCaption(_gpa!.toStringAsFixed(2)),
                    gradient: const LinearGradient(
                      colors: [Color(0xFF4F9DDE), Color(0xFF6C5CE7)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    neonColor: const Color(0xFF4F9DDE),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const GradesScreen()),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: w,
                child: TiltCard(
                  child: _Tile(
                    icon: Icons.assignment_outlined,
                    winterTone: WinterPalette.pineDeep,
                    winterAccent: WinterPalette.frost,
                    label: l.dashboardTasks,
                    gradient: const LinearGradient(
                      colors: [Color(0xFF26C6DA), Color(0xFF00ACC1)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    neonColor: const Color(0xFF26C6DA),
                    onTap: () => context.read<AppNavController>().openTab(
                      3,
                      workSection: 0,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: w,
                child: TiltCard(
                  child: _Tile(
                    icon: Icons.assignment_turned_in_outlined,
                    winterTone: WinterPalette.berryDeep,
                    winterAccent: WinterPalette.gold,
                    label: l.dashboardReportWorks,
                    gradient: const LinearGradient(
                      colors: [Color(0xFFE08F4F), Color(0xFFE05A6B)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    neonColor: const Color(0xFFE08F4F),
                    onTap: () => context.read<AppNavController>().openTab(
                      3,
                      workSection: 1,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _newsPreview(BuildContext context) {
    return FutureBuilder<List<NewsItem>>(
      future: _newsFuture,
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return const ShimmerCarousel();
        }
        final items = snapshot.data!.take(4).toList();
        return NewsCarousel(
          items: items,
          onTap: (item) => Navigator.push(
            context,
            AppRoutes.fadeScale(NewsDetailScreen(item: item)),
          ),
        );
      },
    );
  }

  Widget _hintCard(BuildContext context, String text) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: theme.colorScheme.primary.withValues(alpha: 0.15),
        ),
      ),
      child: Row(
        children: [
          Icon(Icons.info_outline, color: theme.colorScheme.primary, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: theme.colorScheme.onSurface.withValues(alpha: 0.7),
              ),
            ),
          ),
        ],
      ),
    );
  }

  static String _capitalize(String s) =>
      s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
}

class _Tile extends StatelessWidget {
  final IconData icon;
  final String label;
  final String? caption;
  final LinearGradient gradient;
  final Color neonColor;
  final Color winterTone;
  final Color winterAccent;
  final VoidCallback onTap;

  const _Tile({
    required this.icon,
    required this.label,
    this.caption,
    required this.gradient,
    required this.neonColor,
    required this.winterTone,
    required this.winterAccent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final winter = context.glass.isWinter;
    final iconWidget = Icon(
      icon,
      size: 24,
      color: winter ? winterAccent : Colors.white,
    );
    return Container(
      decoration: BoxDecoration(
        gradient: winter ? WinterPalette.tile(winterTone) : gradient,
        border: winter
            ? Border.all(color: winterAccent.withValues(alpha: 0.30))
            : null,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: (winter ? winterTone : neonColor).withValues(
              alpha: winter ? 0.24 : 0.45,
            ),
            blurRadius: 20,
            spreadRadius: 1,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          splashColor: Colors.white.withValues(alpha: 0.15),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (winter)
                  iconWidget
                else
                  iconWidget
                      .animate(onPlay: (c) => c.repeat())
                      .shimmer(
                        duration: 2200.ms,
                        color: Colors.white.withValues(alpha: 0.4),
                        delay: 800.ms,
                      ),
                const SizedBox(height: 7),
                Text(
                  label,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                    fontSize: 10.5,
                    height: 1.25,
                  ),
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (caption != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    caption!,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.85),
                      fontSize: 9,
                      fontWeight: FontWeight.w600,
                    ),
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
