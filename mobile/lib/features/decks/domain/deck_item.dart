class DeckItem {
  const DeckItem({
    required this.id,
    required this.name,
    required this.description,
    required this.colorValue,
    required this.cardCount,
    required this.dueCount,
    required this.createdAt,
    required this.updatedAt,
    required this.revision,
    required this.syncStatus,
  });

  final String id;
  final String name;
  final String description;
  final int colorValue;
  final int cardCount;
  final int dueCount;
  final DateTime createdAt;
  final DateTime updatedAt;
  final int revision;
  final String syncStatus;
}
