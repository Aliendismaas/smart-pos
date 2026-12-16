import '../../../../core/data/hive_database.dart';
import '../../../../core/services/sync_service.dart';
import '../../../../core/sync/sync_collections.dart';
import '../../domain/entities/expense.dart';
import '../../domain/repositories/expense_repository.dart';
import '../models/expense_model.dart';

class ExpenseRepositoryImpl implements ExpenseRepository {
  @override
  Future<void> saveExpense(Expense expense) async {
    final model = ExpenseModel.fromEntity(expense);
    await HiveDatabase.expensesBox.put(expense.id, model);

    await SyncService.record('expenses', expense.id, expenseToSync(expense));
  }

  @override
  Future<List<Expense>> getAllExpenses() async {
    return HiveDatabase.expensesBox.values.toList();
  }

  @override
  Future<void> deleteExpense(String id) async {
    await HiveDatabase.expensesBox.delete(id);

    await SyncService.remove('expenses', id);
  }
}
