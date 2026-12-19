import '../../../../core/data/hive_database.dart';
import '../../../../core/services/sync_service.dart';
import '../../../../core/sync/sync_collections.dart';
import '../../domain/entities/expense.dart';
import '../../domain/repositories/expense_repository.dart';
import '../models/expense_model.dart';
import '../../../safety/activity_log.dart';
import '../../../safety/recycle_bin.dart';

class ExpenseRepositoryImpl implements ExpenseRepository {
  @override
  Future<void> saveExpense(Expense expense) async {
    final before = HiveDatabase.expensesBox.get(expense.id);
    final model = ExpenseModel.fromEntity(expense);
    await HiveDatabase.expensesBox.put(expense.id, model);

    await SyncService.record('expenses', expense.id, expenseToSync(expense));
    if (before == null) {
      await ActivityLog.add(ActivityKind.expenseAdded,
          subject: expense.title, amount: expense.amount);
    } else {
      final changes = <ActivityChange>[
        if (before.amount != expense.amount)
          (field: 'Amount', from: before.amount, to: expense.amount),
        if (before.title != expense.title)
          (field: 'Name', from: before.title, to: expense.title),
        if (before.category != expense.category)
          (field: 'Type', from: before.category, to: expense.category),
      ];
      if (changes.isNotEmpty) {
        await ActivityLog.add(ActivityKind.expenseChanged,
            subject: expense.title, changes: changes);
      }
    }
  }

  @override
  Future<List<Expense>> getAllExpenses() async {
    return HiveDatabase.expensesBox.values.toList();
  }

  @override
  Future<void> deleteExpense(String id) async {
    final expense = HiveDatabase.expensesBox.get(id);
    if (expense != null) {
      await RecycleBin.put(
        collection: 'expenses',
        itemId: id,
        data: expenseToSync(expense),
        name: expense.title,
        amount: expense.amount,
        filePath: expense.photoPath,
      );
    }
    await HiveDatabase.expensesBox.delete(id);

    await SyncService.remove('expenses', id);
  }
}
