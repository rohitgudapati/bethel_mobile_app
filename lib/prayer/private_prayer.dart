/// Private prayer requests ("Private: only the elders").
///
/// Stored in Firestore `privatePrayers/{id}`, apart from the prayer wall, so the rules can
/// keep them to the person who sent one and the elders (admins with the `elder` claim).
/// When the church had no elders at the time, a request goes with audience `admins`, and the
/// church admins read it instead (the form says so).
library;

/// Who reads a private request.
enum PrivateAudience { elders, admins }

class PrivatePrayer {
  const PrivatePrayer({
    required this.id,
    required this.name,
    required this.request,
    required this.category,
    required this.createdAt,
    this.phone = '',
    this.audience = PrivateAudience.elders,
    this.prayedByMe = false,
    this.prayedCount = 0,
  });

  final String id;
  final String name;
  final String request;
  final String category;
  final DateTime createdAt;

  /// The sender's phone number when they signed in with one, for the Call button.
  final String phone;
  final PrivateAudience audience;

  /// This elder tapped "I prayed".
  final bool prayedByMe;

  /// How many of the elders tapped "I prayed".
  final int prayedCount;

  PrivatePrayer copyWith({bool? prayedByMe, int? prayedCount}) => PrivatePrayer(
        id: id,
        name: name,
        request: request,
        category: category,
        createdAt: createdAt,
        phone: phone,
        audience: audience,
        prayedByMe: prayedByMe ?? this.prayedByMe,
        prayedCount: prayedCount ?? this.prayedCount,
      );
}

/// "Pastor John", "Pastor John and Samuel Raju", "A, B and C".
String joinNames(List<String> names) {
  final n = [for (final s in names) if (s.trim().isNotEmpty) s.trim()];
  if (n.isEmpty) return '';
  if (n.length == 1) return n.first;
  return '${n.sublist(0, n.length - 1).join(', ')} and ${n.last}';
}
