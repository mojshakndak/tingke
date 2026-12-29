import 'package:flutter/material.dart';
import 'package:tingke/features/discovery/domain/listening_scene.dart';

import '../l10n/tingke_strings.dart';

/// Tingke's scene seeds.
///
/// Tingke's original scenes are three song titles each. For a Kugou-only
/// personal app that produces a very narrow queue, so these keep the same
/// scene ids/icons but use broader mood and genre keywords. The songs are
/// still ordinary Kugou search results — no platform "scene API" is claimed.
const List<ListeningScene> tingkeScenes = <ListeningScene>[
  ListeningScene(
    id: 'focus',
    l10nKey: 'discoverySceneFocus',
    icon: Icons.center_focus_strong_outlined,
    keywords: Tk.sceneFocusKeywords,
  ),
  ListeningScene(
    id: 'commute',
    l10nKey: 'discoverySceneCommute',
    icon: Icons.directions_subway_outlined,
    keywords: Tk.sceneCommuteKeywords,
  ),
  ListeningScene(
    id: 'workout',
    l10nKey: 'discoverySceneWorkout',
    icon: Icons.fitness_center,
    keywords: Tk.sceneWorkoutKeywords,
  ),
  ListeningScene(
    id: 'rainy',
    l10nKey: 'discoverySceneRainy',
    icon: Icons.umbrella_outlined,
    keywords: Tk.sceneRainyKeywords,
  ),
  ListeningScene(
    id: 'bedtime',
    l10nKey: 'discoverySceneBedtime',
    icon: Icons.bedtime_outlined,
    keywords: Tk.sceneBedtimeKeywords,
  ),
];
