part of 'expense_bloc.dart';

abstract class ExpenseEvent extends Equatable {
  const ExpenseEvent();

  @override
  List<Object> get props => [];
}

class LoadExpensesEvent extends ExpenseEvent {}

class AddExpenseEvent extends ExpenseEvent {
  final Expense expense;
  const AddExpenseEvent(this.expense);

  @override
  List<Object> get props => [expense];
}

class DeleteExpenseEvent extends ExpenseEvent {
  final String id;
  const DeleteExpenseEvent(this.id);

  @override
  List<Object> get props => [id];
}

class ChangeExpenseMonthEvent extends ExpenseEvent {
  final DateTime month;
  const ChangeExpenseMonthEvent(this.month);

  @override
  List<Object> get props => [month];
}
