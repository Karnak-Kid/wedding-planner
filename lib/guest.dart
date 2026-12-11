import 'package:flutter/foundation.dart';

enum GuestSide { bride, groom }

/// A blank likelihood on an incoming CSV row preserves a matched guest’s star.
class GuestCsvRow extends WeddingGuest {
  const GuestCsvRow({
    required super.id,
    required super.name,
    required super.side,
    required super.additionalGuests,
    required this.likelyToCome,
  }) : super(starred: likelyToCome ?? false);

  final bool? likelyToCome;
}

/// A named guest and their optional companions, all counted on the same side.
@immutable
class WeddingGuest {
  const WeddingGuest({
    required this.id,
    required this.name,
    required this.side,
    this.additionalGuests = 0,
    this.starred = false,
  });

  static const maxAdditionalGuests = 1000000;
  final String id, name;
  final GuestSide side;
  final int additionalGuests;
  final bool starred;
  int get headcount => 1 + additionalGuests;

  WeddingGuest copyWith({
    String? name,
    GuestSide? side,
    int? additionalGuests,
    bool? starred,
  }) => WeddingGuest(
    id: id,
    name: name ?? this.name,
    side: side ?? this.side,
    additionalGuests: additionalGuests ?? this.additionalGuests,
    starred: starred ?? this.starred,
  );

  void validate() {
    if (id.trim().isEmpty) throw const FormatException('Missing guest ID');
    if (name.trim().isEmpty) throw const FormatException('Missing guest name');
    if (additionalGuests < 0 || additionalGuests > maxAdditionalGuests) {
      throw const FormatException('Invalid additional guest count');
    }
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'side': side.name,
    'additionalGuests': additionalGuests,
    if (starred) 'starred': true,
  };

  factory WeddingGuest.fromJson(Map<String, dynamic> json) {
    final id = json['id'],
        name = json['name'],
        count = json['additionalGuests'],
        starred = json.containsKey('starred') ? json['starred'] : false;
    final side = GuestSide.values
        .where((s) => s.name == json['side'])
        .firstOrNull;
    if (id is! String ||
        name is! String ||
        count is! int ||
        side == null ||
        starred is! bool) {
      throw const FormatException('Invalid guest record');
    }
    return WeddingGuest(
      id: id,
      name: name,
      side: side,
      additionalGuests: count,
      starred: starred,
    )..validate();
  }
}
