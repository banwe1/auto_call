import '../constants/AppConstants.dart';

/// 客户标签候选构建：预设、自定义与客户实际标签统一去重。
class CustomerLabelOptions {
  CustomerLabelOptions._();

  static List<String> build({
    required List<String> libraryTags,
    required Iterable<String> usedLabels,
  }) {
    final List<String> options = <String>[];
    void add(String value) {
      final String label = value.trim();
      if (label.isEmpty ||
          label == AppConstants.LABEL_ALL_LABELS ||
          options.contains(label)) {
        return;
      }
      options.add(label);
    }

    add(AppConstants.DEFAULT_LABEL);
    for (final String tag in libraryTags) {
      add(tag);
    }
    for (final String label in usedLabels) {
      add(label);
    }
    return options;
  }
}
