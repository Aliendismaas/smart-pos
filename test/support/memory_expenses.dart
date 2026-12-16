import 'package:billing_app/features/expenses/domain/entities/expense.dart';
import 'package:billing_app/features/expenses/domain/repositories/expense_repository.dart';
import 'package:billing_app/features/expenses/domain/usecases/expense_usecases.dart';
import 'package:billing_app/features/expenses/presentation/bloc/expense_bloc.dart';

/// Expenses kept in a map, in place of the Hive box.
class MemoryExpenseRepository implements ExpenseRepository {
  final Map<String, Expense> items;

  MemoryExpenseRepository([List<Expense> initial = const []])
      : items = {for (final e in initial) e.id: e};

  @override
  Future<void> saveExpense(Expense expense) async =>
      items[expense.id] = expense;

  @override
  Future<List<Expense>> getAllExpenses() async => items.values.toList();

  @override
  Future<void> deleteExpense(String id) async => items.remove(id);
}

/// An [ExpenseBloc] over [repo] (or a new empty one), already loading.
ExpenseBloc memoryExpenseBloc([MemoryExpenseRepository? repo]) {
  final r = repo ?? MemoryExpenseRepository();
  return ExpenseBloc(
    saveExpenseUseCase: SaveExpenseUseCase(r),
    getAllExpensesUseCase: GetAllExpensesUseCase(r),
    deleteExpenseUseCase: DeleteExpenseUseCase(r),
  )..add(LoadExpensesEvent());
}
