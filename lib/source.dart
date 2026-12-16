/// Contract for a comic provider. Implementations must obtain permission to
/// use a source and return only pages the user is allowed to access.
abstract interface class ComicSource {
  String get id;
  String get name;
  Future<List<ComicSummary>> search(String query);
  Future<ComicDetails> details(String comicId);
  Future<List<Uri>> chapterPages(String chapterId);
}

class ComicSummary {
  const ComicSummary({required this.id, required this.title, this.cover});
  final String id;
  final String title;
  final Uri? cover;
}

class ComicDetails {
  const ComicDetails({
    required this.comic,
    required this.chapters,
    this.description,
  });
  final ComicSummary comic;
  final List<Chapter> chapters;
  final String? description;
}

class Chapter {
  const Chapter({required this.id, required this.title});
  final String id;
  final String title;
}
