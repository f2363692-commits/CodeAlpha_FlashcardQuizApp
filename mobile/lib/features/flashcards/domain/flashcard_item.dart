import '../../spaced_repetition/domain/fsrs_models.dart';

enum MediaType {
  image('image'),
  audio('audio');

  const MediaType(this.value);
  final String value;

  static MediaType fromValue(String value) {
    return value == 'audio' ? MediaType.audio : MediaType.image;
  }
}

class CardMediaItem {
  const CardMediaItem({
    required this.id,
    required this.cardId,
    required this.mediaType,
    required this.localPath,
    required this.originalName,
    required this.mimeType,
    required this.sizeBytes,
    this.checksumSha256,
    required this.uploadStatus,
    required this.createdAt,
  });

  final String id;
  final String cardId;
  final MediaType mediaType;
  final String localPath;
  final String originalName;
  final String mimeType;
  final int sizeBytes;
  final String? checksumSha256;
  final String uploadStatus;
  final DateTime createdAt;
}

class FlashcardItem {
  const FlashcardItem({
    required this.id,
    this.deckId,
    this.deckName,
    required this.question,
    required this.answer,
    required this.createdAt,
    required this.updatedAt,
    required this.revision,
    required this.syncStatus,
    required this.fsrsState,
    this.media = const [],
  });

  final String id;
  final String? deckId;
  final String? deckName;
  final String question;
  final String answer;
  final DateTime createdAt;
  final DateTime updatedAt;
  final int revision;
  final String syncStatus;
  final FsrsScheduleState fsrsState;
  final List<CardMediaItem> media;

  CardMediaItem? get imageMedia {
    for (final item in media) {
      if (item.mediaType == MediaType.image) return item;
    }
    return null;
  }

  CardMediaItem? get audioMedia {
    for (final item in media) {
      if (item.mediaType == MediaType.audio) return item;
    }
    return null;
  }

  FlashcardItem copyWith({
    String? deckId,
    String? deckName,
    String? question,
    String? answer,
    DateTime? updatedAt,
    int? revision,
    String? syncStatus,
    FsrsScheduleState? fsrsState,
    List<CardMediaItem>? media,
  }) {
    return FlashcardItem(
      id: id,
      deckId: deckId ?? this.deckId,
      deckName: deckName ?? this.deckName,
      question: question ?? this.question,
      answer: answer ?? this.answer,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      revision: revision ?? this.revision,
      syncStatus: syncStatus ?? this.syncStatus,
      fsrsState: fsrsState ?? this.fsrsState,
      media: media ?? this.media,
    );
  }
}

enum CardFilterStatus {
  all,
  newCard,
  due,
  overdue,
  learning,
}

enum CardSortOrder {
  newest,
  oldest,
  updated,
  due,
  alphabetical,
}
