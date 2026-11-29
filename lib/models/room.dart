/// Represents a bookable meeting room and its physical location and amenities.
class Room {
  final String id;
  final String name;
  final String building;
  final String floor;
  final int capacity;
  final List<String> amenities;
  final String? description;
  final bool isActive;
  final String? imageUrl;

  /// Creates a [Room] instance.
  Room({
    required this.id,
    required this.name,
    required this.building,
    required this.floor,
    required this.capacity,
    required this.amenities,
    this.description,
    this.isActive = true,
    this.imageUrl,
  });

  /// Deserializes a [Room] from a JSON map.
  factory Room.fromJson(Map<String, dynamic> json) {
    return Room(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      building: json['building']?.toString() ?? '',
      floor: json['floor']?.toString() ?? '',
      capacity: (json['capacity'] as num?)?.toInt() ?? 0,
      amenities: List<String>.from(json['amenities'] ?? []),
      description: json['description']?.toString(),
      isActive: json['isActive'] ?? true,
      imageUrl: json['imageUrl']?.toString(),
    );
  }

  /// Serializes this [Room] to a JSON map.
  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'building': building,
      'floor': floor,
      'capacity': capacity,
      'amenities': amenities,
      'description': description,
      'isActive': isActive,
      'imageUrl': imageUrl,
    };
  }

  /// Returns a copy of this [Room] with updated fields.
  Room copyWith({
    String? id,
    String? name,
    String? building,
    String? floor,
    int? capacity,
    List<String>? amenities,
    String? description,
    bool? isActive,
    String? imageUrl,
  }) {
    return Room(
      id: id ?? this.id,
      name: name ?? this.name,
      building: building ?? this.building,
      floor: floor ?? this.floor,
      capacity: capacity ?? this.capacity,
      amenities: amenities ?? this.amenities,
      description: description ?? this.description,
      isActive: isActive ?? this.isActive,
      imageUrl: imageUrl ?? this.imageUrl,
    );
  }

  /// Human-readable building and floor label.
  String get fullLocation => '$building, Floor $floor';

  /// Returns `true` when [amenity] matches any room amenity (case-insensitive).
  bool hasAmenity(String amenity) =>
      amenities.map((a) => a.toLowerCase()).contains(amenity.toLowerCase());
}
