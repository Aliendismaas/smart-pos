import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../domain/sales_queries.dart';
import 'bloc/sales_bloc.dart';

extension SalesOf on BuildContext {
  /// The shop's sales, to ask while building; the widget rebuilds when they
  /// change. Empty when there is no SalesBloc above.
  SalesQueries watchSales() =>
      select((SalesBloc? b) => b?.state)?.queries ?? ListSales.empty;

  /// The same, without rebuilding (for taps and other one-off reads).
  SalesQueries readSales() =>
      read<SalesBloc?>()?.state.queries ?? ListSales.empty;
}
