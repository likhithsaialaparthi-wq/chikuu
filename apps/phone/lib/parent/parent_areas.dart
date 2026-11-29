// The 8 area tiles on the parent Plan and Report tabs, and which library
// areas (manifest `area` ids, content/areas.json) each one covers.
import 'package:flutter/material.dart';

import '../library/models.dart';

class ParentArea {
  final String label;
  final IconData icon;
  final Set<String> areaIds;
  const ParentArea(this.label, this.icon, this.areaIds);

  bool covers(TopicTags t) => areaIds.contains(t.area);
}

const List<ParentArea> kParentAreas = [
  ParentArea('Thinking', Icons.psychology_outlined, {'thinking'}),
  ParentArea('Language', Icons.record_voice_over_outlined, {'language', 'literacy'}),
  ParentArea('Stories', Icons.auto_stories_outlined, {'stories'}),
  ParentArea('Maths', Icons.calculate_outlined, {'numbers'}),
  ParentArea('Games', Icons.directions_run, {'body'}),
  ParentArea('Creativity', Icons.music_note_outlined, {'music'}),
  ParentArea('Culture', Icons.temple_hindu_outlined, {'culture', 'festivals', 'world'}),
  ParentArea('Habits', Icons.favorite_border, {'feelings'}),
];
