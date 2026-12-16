import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../models/schedule_event.dart';
import '../services/campus_map.dart';
import '../theme/app_colors.dart';
import '../theme/app_glass.dart';
import '../theme/app_metrics.dart';
import '../theme/winter_palette.dart';
import 'winter_decorations.dart';
import 'accent_bar.dart';
import 'status_pill.dart';

class LessonCard extends StatelessWidget {
  final ScheduleEvent event;
  final VoidCallback? onTap;

  /// Группа, чьё расписание открыто, — см. [ScheduleEvent.groupsLabel].
  final String? ownGroup;

  const LessonCard({super.key, required this.event, this.onTap, this.ownGroup});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final glass = context.glass;
    final kindColor = AppColors.forKindOfWork(event.kindOfWork);
    final accent = !glass.isWinter
        ? kindColor
        : switch (kindColor) {
            AppColors.statusSuccess => WinterPalette.pine,
            AppColors.statusWarning => WinterPalette.gold,
            AppColors.statusDanger => WinterPalette.cranberry,
            _ => WinterPalette.frost,
          };
    final shape = BorderRadius.circular(AppRadius.card);
    final showRoute = hasCampusAddress(event.building);
    final groups = event.groupsLabel(ownGroup: ownGroup);

    return Material(
      color: glass.cardFill,
      borderRadius: shape,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: shape,
        // Stack, а не IntrinsicHeight+Row: полоска через Positioned, поэтому
        // у содержимого нормально ограниченная ширина и Expanded работает.
        child: Stack(
          children: [
            if (glass.isWinter) const Positioned.fill(child: WinterCardSnow()),
            Positioned(left: 0, top: 0, bottom: 0, child: AccentBar(accent)),
            Padding(
              padding: EdgeInsets.fromLTRB(19, 12, onTap != null ? 38 : 14, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      StatusPill(
                        '${event.beginLesson} – ${event.endLesson}',
                        color: accent,
                        icon: Icons.schedule,
                      ),
                      if (event.kindOfWork.isNotEmpty)
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerRight,
                            child: Container(
                              constraints: const BoxConstraints(maxWidth: 150),
                              margin: const EdgeInsets.only(left: 6),
                              child: StatusPill(
                                event.kindOfWork,
                                color: accent,
                                dense: true,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(event.discipline, style: theme.textTheme.titleMedium),
                  const SizedBox(height: 8),
                  // Аудитория — пилюлей, как подгруппа: это то, что чаще
                  // всего ищут глазами в списке пар, обычный серый текст
                  // среди преподавателя и потока в глаза не бросался.
                  if (event.location.isNotEmpty) ...[
                    StatusPill(
                      event.location,
                      color: accent,
                      icon: Icons.place_outlined,
                      dense: true,
                    ),
                    const SizedBox(height: 8),
                  ],
                  if (event.lecturer.isNotEmpty)
                    _row(context, Icons.person_outline, event.lecturer),
                  if (groups.isNotEmpty)
                    _row(context, Icons.groups_2_outlined, groups),
                  if (event.subgroupNumber.isNotEmpty || showRoute) ...[
                    const SizedBox(height: 9),
                    Row(
                      children: [
                        if (event.subgroupNumber.isNotEmpty)
                          StatusPill(
                            l.scheduleSubgroupN(
                              int.parse(event.subgroupNumber),
                            ),
                            color: accent,
                            icon: Icons.people,
                            dense: true,
                          ),
                        const Spacer(),
                        if (showRoute)
                          GestureDetector(
                            onTap: () =>
                                openCampusRoute(context, event.building),
                            behavior: HitTestBehavior.opaque,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.map_outlined,
                                  size: 14,
                                  color: theme.colorScheme.primary,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  l.scheduleRoute,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.primary,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            if (onTap != null)
              Positioned(
                right: 10,
                top: 0,
                bottom: 0,
                child: Center(
                  child: Icon(
                    Icons.chevron_right,
                    size: 18,
                    color: glass.textFaint,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _row(BuildContext context, IconData icon, String text) {
    final theme = Theme.of(context);
    final muted = context.glass.textMuted;
    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Row(
        children: [
          Icon(icon, size: 14, color: muted),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
