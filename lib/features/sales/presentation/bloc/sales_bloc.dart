import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import '../../domain/entities/sale_transaction.dart';
import '../../domain/sales_queries.dart';
import '../../domain/usecases/sales_usecases.dart';

part 'sales_event.dart';
part 'sales_state.dart';

/// Tells screens when the sales changed. It no longer holds the sales:
/// screens ask [SalesState.queries] for just what they show.
class SalesBloc extends Bloc<SalesEvent, SalesState> {
  final SaveSaleUseCase saveSaleUseCase;
  final GetAllSalesUseCase getAllSalesUseCase;

  SalesBloc({
    required this.saveSaleUseCase,
    required this.getAllSalesUseCase,
  }) : super(SalesState(
          selectedMonth: DateTime.now(),
          queries: getAllSalesUseCase.repository.queries,
        )) {
    on<LoadDashboardEvent>(_onLoadDashboard);
    on<SaveSaleEvent>(_onSaveSale);
    on<ChangeMonthEvent>(_onChangeMonth);
  }

  /// The sales may have changed (synced, restored, another business
  /// opened): screens ask again.
  void _onLoadDashboard(LoadDashboardEvent event, Emitter<SalesState> emit) {
    emit(state.copyWith(
      queries: getAllSalesUseCase.repository.queries,
      revision: state.revision + 1,
      isLoading: false,
    ));
  }

  Future<void> _onSaveSale(
      SaveSaleEvent event, Emitter<SalesState> emit) async {
    try {
      await saveSaleUseCase(event.transaction);
      emit(state.copyWith(revision: state.revision + 1));
    } catch (e) {
      emit(state.copyWith(error: e.toString()));
    }
  }

  void _onChangeMonth(ChangeMonthEvent event, Emitter<SalesState> emit) {
    emit(state.copyWith(selectedMonth: event.month));
  }
}
