import 'dart:convert';

/// Someone to reach in an emergency.
class EmergencyContact {
  const EmergencyContact({this.name = '', this.phone = ''});

  final String name;
  final String phone;

  bool get hasPhone => phone.trim().isNotEmpty;

  EmergencyContact copyWith({String? name, String? phone}) =>
      EmergencyContact(name: name ?? this.name, phone: phone ?? this.phone);

  Map<String, dynamic> toJson() => {'name': name, 'phone': phone};

  factory EmergencyContact.fromJson(Map<String, dynamic> json) =>
      EmergencyContact(
        name: json['name'] as String? ?? '',
        phone: json['phone'] as String? ?? '',
      );
}

/// A household's emergency plan. Stored only on this phone.
class FamilyPlan {
  const FamilyPlan({
    this.meetingPlace = '',
    this.medicalNotes = '',
    this.contacts = const [],
  });

  final String meetingPlace;
  final String medicalNotes;
  final List<EmergencyContact> contacts;

  /// Done enough to help: a place to meet and at least one number to reach.
  bool get isComplete =>
      meetingPlace.trim().isNotEmpty && contacts.any((c) => c.hasPhone);

  /// Phone numbers of the saved contacts.
  List<String> get phoneNumbers =>
      [for (final c in contacts) if (c.hasPhone) c.phone.trim()];

  FamilyPlan copyWith({
    String? meetingPlace,
    String? medicalNotes,
    List<EmergencyContact>? contacts,
  }) =>
      FamilyPlan(
        meetingPlace: meetingPlace ?? this.meetingPlace,
        medicalNotes: medicalNotes ?? this.medicalNotes,
        contacts: contacts ?? this.contacts,
      );

  String encode() => json.encode({
        'meetingPlace': meetingPlace,
        'medicalNotes': medicalNotes,
        'contacts': [for (final c in contacts) c.toJson()],
      });

  /// An empty plan when [source] is missing or unreadable.
  factory FamilyPlan.decode(String? source) {
    if (source == null || source.isEmpty) return const FamilyPlan();
    try {
      final map = json.decode(source) as Map<String, dynamic>;
      return FamilyPlan(
        meetingPlace: map['meetingPlace'] as String? ?? '',
        medicalNotes: map['medicalNotes'] as String? ?? '',
        contacts: [
          for (final c in (map['contacts'] as List? ?? const []))
            EmergencyContact.fromJson(c as Map<String, dynamic>),
        ],
      );
    } catch (_) {
      return const FamilyPlan();
    }
  }
}
