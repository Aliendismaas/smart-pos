import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

extension GoBack on BuildContext {
  /// Back to the page before this one, or to [otherwise] when there is none:
  /// a page refreshed in a browser, or opened by its address.
  void goBack(String otherwise) => canPop() ? pop() : go(otherwise);
}
