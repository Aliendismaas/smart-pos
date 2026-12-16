part of 'expense_bloc.dart';

class ExpenseState extends Equatable {
  final List<Expense> allExpenses;
  final bool isLoading;
  final String? error;
  final DateTime selectedMonth;

  const ExpenseState({
    this.allExpenses = const [],
    this.isLoading = false,
    this.error,
    required this.selectedMonth,
  });

  ExpenseState copyWith({
    List<Expense>? allExpenses,
    bool? isLoading,
    String? error,
    DateTime? selectedMonth,
  }) {
    return ExpenseState(
      allExpenses: allExpenses ?? this.allExpenses,
      isLoading: isLoading ?? this.isLoading,
      error: error,
      selectedMonth: selectedMonth ?? this.selectedMonth,
    );
  }

  // --- Computed Analytics ---

  double get todayTotal {
    final now = DateTime.now();
    return allExpenses
        .where((e) =>
            e.dateTime.year == now.year &&
            e.dateTime.month == now.month &&
            e.dateTime.day == now.day)
        .fold(0.0, (sum, e) => sum + e.amount);
  }

  double get monthTotal {
    final now = DateTime.now();
    return allExpenses
        .where((e) =>
            e.dateTime.year == now.year &&
            e.dateTime.month == now.month)
        .fold(0.0, (sum, e) => sum + e.amount);
  }

  double get yearTotal {
    final now = DateTime.now();
    return allExpenses
        .where((e) => e.dateTime.year == now.year)
        .fold(0.0, (sum, e) => sum + e.amount);
  }

  double get allTimeTotal =>
      allExpenses.fold(0.0, (sum, e) => sum + e.amount);

  double get monthUnplanned {
    final now = DateTime.now();
    return allExpenses
        .where((e) =>
            e.dateTime.year == now.year &&
            e.dateTime.month == now.month &&
            e.type == 'unplanned')
        .fold(0.0, (sum, e) => sum + e.amount);
  }

  double get monthRecurring {
    final now = DateTime.now();
    return allExpenses
        .where((e) =>
            e.dateTime.year == now.year &&
            e.dateTime.month == now.month &&
            e.type == 'recurring')
        .fold(0.0, (sum, e) => sum + e.amount);
  }

  Map<int, double> get dailyExpensesForMonth {
    final Map<int, double> result = {};
    for (final exp in allExpenses) {
      if (exp.dateTime.year == selectedMonth.year &&
          exp.dateTime.month == selectedMonth.month) {
        final day = exp.dateTime.day;
        result[day] = (result[day] ?? 0.0) + exp.amount;
      }
    }
    return result;
  }

  @override
  List<Object?> get props => [allExpenses, isLoading, error, selectedMonth];
}
