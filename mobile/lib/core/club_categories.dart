const clubCategories = [
  'Tech',
  'Engineering',
  'Entrepreneurship',
  'Leadership',
  'Social Impact',
  'Arts',
  'Sports',
];

/// Student discovery presents historical Tech and Engineering records as one
/// family while the stored category values remain unchanged.
const clubDiscoveryCategories = [
  'Technology',
  'Entrepreneurship',
  'Leadership',
  'Social Impact',
  'Arts',
  'Sports',
];

String displayClubCategory(String category) {
  final normalized = category.trim().toLowerCase();
  if (normalized == 'tech' ||
      normalized == 'technology' ||
      normalized == 'engineering') {
    return 'Technology';
  }
  return category;
}
