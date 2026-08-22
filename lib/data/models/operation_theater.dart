import 'dart:convert';

class OperationTheater {
  final String id;
  final String name;
  final String code;
  final DateTime createdAt;

  OperationTheater({
    required this.id,
    required this.name,
    required this.code,
    required this.createdAt,
  });

  OperationTheater copyWith({
    String? id,
    String? name,
    String? code,
    DateTime? createdAt,
  }) {
    return OperationTheater(
      id: id ?? this.id,
      name: name ?? this.name,
      code: code ?? this.code,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'code': code,
      'createdAt': createdAt.toIso8601String(),
    };
  }

  factory OperationTheater.fromMap(Map<String, dynamic> map, {String? docId}) {
    return OperationTheater(
      id: docId ?? map['id'] ?? '',
      name: map['name'] ?? '',
      code: map['code'] ?? '',
      createdAt: map['createdAt'] != null 
          ? DateTime.parse(map['createdAt']) 
          : DateTime.now(),
    );
  }

  String toJson() => json.encode(toMap());

  factory OperationTheater.fromJson(String source) => OperationTheater.fromMap(json.decode(source));
}
