import '../entities/expense.dart';

abstract class ExpenseRepository {
  Future<void> saveExpense(Expense expense);
  Future<List<Expense>> getAllExpenses();
  Future<void> deleteExpense(String id);
}
