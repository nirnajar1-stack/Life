/// Maps food subcategories → behavioral budget bucket keys.
String? foodBehaviorBucketKey(String? subCategory) {
  switch ((subCategory ?? '').trim()) {
    case 'סופר':
      return 'home_food';
    case 'מסעדות':
    case 'משלוחים':
    case 'בתי קפה':
      return 'out_of_home_food';
    case 'חטיפים':
    case 'שתייה':
      return 'snacks_drinks';
    default:
      return null;
  }
}

const String foodCategoryName = 'מזון';
const String homeFoodBucketKey = 'home_food';
const double homeFoodRatioTarget = 0.60;
