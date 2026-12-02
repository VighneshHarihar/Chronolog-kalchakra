// The defaults the thread starts with. Ids are the PWA's stable ids, so a database from the PWA and one seeded here
// agree, and a future sync merges them record by record.
import 'models.dart';

/// ChronoLog's six focuses (lakṣya), kept as the defaults.
const defaultFocuses = <Focus>[
  Focus(id: 'f-relax', title: 'Relaxation', color: 0xFF7A9E9F, order: 0),
  Focus(id: 'f-fun', title: 'Fun', color: 0xFFC4A35A, order: 1),
  Focus(id: 'f-creative', title: 'Creative Expressions', color: 0xFFB07BAC, order: 2),
  Focus(id: 'f-career', title: 'Career, Work & Money', color: 0xFF6B8FCE, order: 3),
  Focus(id: 'f-people', title: 'Friends & Family', color: 0xFFD4786A, order: 4),
  Focus(id: 'f-health', title: 'Health & Fitness', color: 0xFF6AAB7A, order: 5),
];

/// Colours offered for a new focus: desaturated, legible on both themes.
const focusColors = <int>[
  0xFF7A9E9F, 0xFFC4A35A, 0xFFB07BAC, 0xFF6B8FCE, 0xFFD4786A, 0xFF6AAB7A, //
  0xFF9C8FD6, 0xFFC98A5B, 0xFF5FA3B8, 0xFFA3A35A, 0xFFC77391, 0xFF8A9099,
];

const _focusOf = <String, String>{
  'k-breathe': 'f-relax', 'k-nap': 'f-relax', 'k-readfun': 'f-relax', 'k-chores': 'f-relax', //
  'k-tv': 'f-fun', 'k-gaming': 'f-fun', 'k-social': 'f-fun', 'k-play': 'f-fun',
  'k-motion': 'f-creative', 'k-journal': 'f-creative', 'k-art': 'f-creative', 'k-ideas': 'f-creative',
  'k-code': 'f-career', 'k-repos': 'f-career', 'k-deep': 'f-career', 'k-meet': 'f-career', 'k-money': 'f-career',
  'k-call': 'f-people', 'k-family': 'f-people', 'k-friends': 'f-people', 'k-serve': 'f-people',
  'k-gym': 'f-health', 'k-run': 'f-health', 'k-eat': 'f-health', 'k-yoga': 'f-health', 'k-sleep': 'f-health',
};

Activity _act(String id, String title, Kosha kosha, TimeQuality quality, int minutes, int order, [bool rest = false]) =>
    Activity(id: id, title: title, kosha: kosha, quality: quality, minutes: minutes, order: order, rest: rest, focusId: _focusOf[id]);

/// The whole day, sheath by sheath.
final defaultActivities = <Activity>[
  _act('k-sleep', 'Sleep', Kosha.anna, TimeQuality.sustain, 480, 0, true),
  _act('k-nap', 'Napping / Resting', Kosha.anna, TimeQuality.sustain, 30, 1, true),
  _act('k-eat', 'Meal Prep / Eating', Kosha.anna, TimeQuality.sustain, 30, 2),
  _act('k-gym', 'Workout / Gym Session', Kosha.anna, TimeQuality.shreyas, 60, 3),
  _act('k-run', 'Running / Walking', Kosha.anna, TimeQuality.shreyas, 30, 4),
  _act('k-errands', 'Commute / Errands', Kosha.anna, TimeQuality.sustain, 30, 5),
  _act('k-breathe', 'Meditating / Breathing', Kosha.prana, TimeQuality.shreyas, 15, 10),
  _act('k-yoga', 'Yoga / Stretching', Kosha.prana, TimeQuality.shreyas, 20, 11),
  _act('k-chores', 'Unwinding / Mindless Chores', Kosha.prana, TimeQuality.sustain, 20, 12),
  _act('k-call', 'Catching up / Phone Call', Kosha.manas, TimeQuality.shreyas, 30, 20),
  _act('k-family', 'Quality Time with Family', Kosha.manas, TimeQuality.shreyas, 60, 21),
  _act('k-friends', 'Hanging out with Friends', Kosha.manas, TimeQuality.shreyas, 90, 22),
  _act('k-journal', 'Writing / Journaling', Kosha.manas, TimeQuality.shreyas, 30, 23),
  _act('k-readfun', 'Reading for Pleasure', Kosha.manas, TimeQuality.shreyas, 30, 24),
  _act('k-tv', 'Watching Movies / TV Shows', Kosha.manas, TimeQuality.preyas, 60, 25),
  _act('k-gaming', 'Gaming', Kosha.manas, TimeQuality.preyas, 45, 26),
  _act('k-social', 'Social Media / Browsing', Kosha.manas, TimeQuality.preyas, 20, 27),
  _act('k-deep', 'Deep Focused Work', Kosha.vijnana, TimeQuality.shreyas, 90, 30),
  _act('k-code', 'Coding / Software Development', Kosha.vijnana, TimeQuality.shreyas, 60, 31),
  _act('k-ideas', 'Brainstorming & Ideation', Kosha.vijnana, TimeQuality.shreyas, 30, 32),
  _act('k-meet', 'Meetings / Administrative Tasks', Kosha.vijnana, TimeQuality.sustain, 30, 33),
  _act('k-repos', 'Managing Repositories & Permissions', Kosha.vijnana, TimeQuality.sustain, 30, 34),
  _act('k-money', 'Financial Planning / Housing & Property Operations', Kosha.vijnana, TimeQuality.sustain, 45, 35),
  _act('k-motion', 'Digital Video Animation & Motion Graphics', Kosha.ananda, TimeQuality.shreyas, 60, 40),
  _act('k-art', 'Design & Art Projects', Kosha.ananda, TimeQuality.shreyas, 45, 41),
  _act('k-play', 'Hobbies & Play', Kosha.ananda, TimeQuality.shreyas, 40, 42),
  _act('k-serve', 'Community / Society Service', Kosha.ananda, TimeQuality.shreyas, 45, 43),
];

/// Before anything is named: awake, unaccounted.
Snap unnamed([Kosha kosha = Kosha.prana]) => Snap(title: 'Awake, unnamed', kosha: kosha, sphere: kosha.sphere, quality: TimeQuality.sustain);
