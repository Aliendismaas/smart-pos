import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import '../../domain/entities/sale_transaction.dart';
import '../../domain/usecases/sales_usecases.dart';

part 'sales_event.dart';
part 'sales_state.dart';

class SalesBloc extends Bloc<SalesEvent, SalesState> {
  final SaveSaleUseCase saveSaleUseCase;
  final GetAllSalesUseCase getAllSalesUseCase;

  SalesBloc({
    required this.saveSaleUseCase,
    required this.getAllSalesUseCase,
  }) : super(SalesState(selectedMonth: DateTime.now())) {
    on<LoadDashboardEvent>(_onLoadDashboard);
    on<SaveSaleEvent>(_onSaveSale);
    on<ChangeMonthEvent>(_onChangeMonth);
  }

  Future<void> _onLoadDashboard(
      LoadDashboardEvent event, Emitter<SalesState> emit) async {
    emit(state.copyWith(isLoading: true));
    try {
      final sales = await getAllSalesUseCase();
      emit(state.copyWith(allSales: sales, isLoading: false));
    } catch (e) {
      emit(state.copyWith(isLoading: false, error: e.toString()));
    }
  }

  Future<void> _onSaveSale(
      SaveSaleEvent event, Emitter<SalesState> emit) async {
    try {
      await saveSaleUseCase(event.transaction);
      final sales = await getAllSalesUseCase();
      emit(state.copyWith(allSales: sales));
    } catch (e) {
      emit(state.copyWith(error: e.toString()));
    }
  }

  void _onChangeMonth(ChangeMonthEvent event, Emitter<SalesState> emit) {
    emit(state.copyWith(selectedMonth: event.month));
  }
}
