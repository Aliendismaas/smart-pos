import '../entities/expense.dart';
import '../repositories/expense_repository.dart';

class SaveExpenseUseCase {
  final ExpenseRepository repository;
  SaveExpenseUseCase(this.repository);

  Future<void> call(Expense expense) => repository.saveExpense(expense);
}

class GetAllExpensesUseCase {
  final ExpenseRepository repository;
  GetAllExpensesUseCase(this.repository);

  Future<List<Expense>> call() => repository.getAllExpenses();
}

class DeleteExpenseUseCase {
  final ExpenseRepository repository;
  DeleteExpenseUseCase(this.repository);

  Future<void> call(String id) => repository.deleteExpense(id);
}
