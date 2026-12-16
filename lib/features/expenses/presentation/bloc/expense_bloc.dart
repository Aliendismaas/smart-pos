import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import '../../domain/entities/expense.dart';
import '../../domain/usecases/expense_usecases.dart';

part 'expense_event.dart';
part 'expense_state.dart';

class ExpenseBloc extends Bloc<ExpenseEvent, ExpenseState> {
  final SaveExpenseUseCase saveExpenseUseCase;
  final GetAllExpensesUseCase getAllExpensesUseCase;
  final DeleteExpenseUseCase deleteExpenseUseCase;

  ExpenseBloc({
    required this.saveExpenseUseCase,
    required this.getAllExpensesUseCase,
    required this.deleteExpenseUseCase,
  }) : super(ExpenseState(selectedMonth: DateTime.now())) {
    on<LoadExpensesEvent>(_onLoadExpenses);
    on<AddExpenseEvent>(_onAddExpense);
    on<DeleteExpenseEvent>(_onDeleteExpense);
    on<ChangeExpenseMonthEvent>(_onChangeMonth);
  }

  Future<void> _onLoadExpenses(
      LoadExpensesEvent event, Emitter<ExpenseState> emit) async {
    emit(state.copyWith(isLoading: true));
    try {
      final expenses = await getAllExpensesUseCase();
      emit(state.copyWith(allExpenses: expenses, isLoading: false));
    } catch (e) {
      emit(state.copyWith(isLoading: false, error: e.toString()));
    }
  }

  Future<void> _onAddExpense(
      AddExpenseEvent event, Emitter<ExpenseState> emit) async {
    emit(state.copyWith(isLoading: true));
    try {
      await saveExpenseUseCase(event.expense);
      final expenses = await getAllExpensesUseCase();
      emit(state.copyWith(allExpenses: expenses, isLoading: false));
    } catch (e) {
      emit(state.copyWith(isLoading: false, error: e.toString()));
    }
  }

  Future<void> _onDeleteExpense(
      DeleteExpenseEvent event, Emitter<ExpenseState> emit) async {
    emit(state.copyWith(isLoading: true));
    try {
      await deleteExpenseUseCase(event.id);
      final expenses = await getAllExpensesUseCase();
      emit(state.copyWith(allExpenses: expenses, isLoading: false));
    } catch (e) {
      emit(state.copyWith(isLoading: false, error: e.toString()));
    }
  }

  void _onChangeMonth(ChangeExpenseMonthEvent event, Emitter<ExpenseState> emit) {
    emit(state.copyWith(selectedMonth: event.month));
  }
}
