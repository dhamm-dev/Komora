// ignore: deprecated_member_use
import 'package:flutter/material.dart';

const genreLabels = <String, String>{
  'action': 'Action', 'adventure': 'Adventure', 'comedy': 'Comedy',
  'drama': 'Drama', 'fantasy': 'Fantasy', 'isekai': 'Isekai',
  'romance': 'Romance', 'school-life': 'School Life', 'slice-of-life': 'Slice of Life',
  'supernatural': 'Supernatural', 'martial-arts': 'Martial Arts', 'mystery': 'Mystery',
  'horror': 'Horror', 'sci-fi': 'Sci-fi', 'sports': 'Sports', 'historical': 'Historical',
};
String canonicalGenre(String value) => value.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');
bool matchesAllGenres(Set<String> available, Set<String> selected) => available.containsAll(selected);
final selectedExploreGenres = ValueNotifier<Set<String>>({});
final exploreNavigationRequests = ValueNotifier<int>(0);

void openExploreGenre(BuildContext context, String genre) {
  selectedExploreGenres.value = {canonicalGenre(genre)};
  Navigator.of(context).popUntil((route) => route.isFirst);
  exploreNavigationRequests.value++;
}
