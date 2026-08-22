import 'dart:convert';

class Ward {
  final String id;
  final String name;
  final String code;
  final int capacity;
  final DateTime createdAt;

  Ward({
    required this.id,
    required this.name,
    required this.code,
    required this.capacity,
    required this.createdAt,
  });

  Ward copyWith({
    String? id,
    String? name,
    String? code,
    int? capacity,
    DateTime? createdAt,
  }) {
    return Ward(
      id: id ?? this.id,
      name: name ?? this.name,
      code: code ?? this.code,
      capacity: capacity ?? this.capacity,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'code': code,
      'capacity': capacity,
      'createdAt': createdAt.toIso8601String(),
    };
  }

  factory Ward.fromMap(Map<String, dynamic> map, {String? docId}) {
    return Ward(
      id: docId ?? map['id'] ?? '',
      name: map['name'] ?? '',
      code: map['code'] ?? '',
      capacity: map['capacity'] ?? 0,
      createdAt: map['createdAt'] != null 
          ? DateTime.parse(map['createdAt']) 
          : DateTime.now(),
    );
  }

  String toJson() => json.encode(toMap());

  factory Ward.fromJson(String source) => Ward.fromMap(json.decode(source));
}
