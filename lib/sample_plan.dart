part of 'planner.dart';

PlannerStore _seed(PlannerStore store, DateTime now) {
  DateTime day(int offset, [int hour = 0]) =>
      DateTime(now.year, now.month, now.day + offset, hour);
  BudgetOption option(
    String id,
    String name,
    String about,
    int guests,
    List<(String, String, double, bool)> costs,
  ) => BudgetOption(
    id: id,
    name: name,
    description: about,
    guests: guests,
    items: [
      for (final (i, cost) in costs.indexed)
        CostItem(
          id: '$id-$i',
          name: cost.$1,
          category: cost.$2,
          amount: cost.$3,
          perGuest: cost.$4,
          isExample: true,
        ),
    ],
  );
  store._options = [
    option(
      'glass',
      'The Glasshouse',
      'A garden ceremony beneath the glass.',
      100,
      [
        ('Glasshouse venue hire', 'Venue', 7800, false),
        ('Seasonal dinner menu', 'Catering', 92, true),
        ('Garden floral arrangements', 'Flowers', 2300, false),
        ('Full-day photography', 'Photography', 3200, false),
        ('String quartet', 'Music', 1450, false),
        ('Table linens & place settings', 'Decor', 9, true),
      ],
    ),
    option(
      'willow',
      'Willow Estate',
      'A country house for a weekend together.',
      100,
      [
        ('Estate & grounds', 'Venue', 11000, false),
        ('Estate wedding breakfast', 'Catering', 105, true),
        ('Florals & table styling', 'Flowers', 3100, false),
        ('Photography collection', 'Photography', 3500, false),
        ('Evening band', 'Music', 2800, false),
      ],
    ),
    option(
      'seaside',
      'Seaside Pavilion',
      'Ocean air and a sunset reception.',
      80,
      [
        ('Pavilion hire', 'Venue', 6200, false),
        ('Coastal family-style menu', 'Catering', 95, true),
        ('Ceremony flowers', 'Flowers', 1800, false),
        ('Photography collection', 'Photography', 3000, false),
        ('Acoustic duo', 'Music', 1250, false),
      ],
    ),
  ];
  store.selectedOptionId = 'glass';
  store._events = [
    PlannerEvent(
      id: 'tour',
      title: 'Glasshouse venue tour',
      start: day(2, 10),
      end: day(2, 11),
      allDay: false,
      description:
          'Walk through the ceremony space and ask about the rain plan.',
    ),
    PlannerEvent(
      id: 'tasting',
      title: 'Menu tasting',
      start: day(6, 14),
      end: day(6, 16),
      allDay: false,
      description: 'Try the seasonal menu and vegetarian options.',
    ),
  ];
  store._tasks = [
    PlannerTask(
      id: 'quotes',
      title: 'Request floral quotes',
      due: day(1),
      done: false,
      notes: 'Ask for separate ceremony and reception prices.',
    ),
    PlannerTask(
      id: 'guest-list',
      title: 'Draft the guest list',
      due: day(4),
      done: false,
      notes: 'Compare the total with each venue’s capacity.',
    ),
    const PlannerTask(
      id: 'music',
      title: 'Shortlist ceremony music',
      due: null,
      done: false,
      notes: '',
    ),
  ];
  store._notes = [
    PlannerNote(
      id: 'questions',
      title: 'Questions for the venue tour',
      body: 'What is included in the rental price?\nIs there a covered ceremony space if it rains?\nWhen can the florist and caterer arrive?',
      updated: now,
    ),
    PlannerNote(
      id: 'flowers',
      title: 'Flowers & colors',
      body: 'Garden roses, soft ivory linens, and a little olive green. Ask the florist which stems will be in season.',
      updated: now,
    ),
  ];
  return store;
}
