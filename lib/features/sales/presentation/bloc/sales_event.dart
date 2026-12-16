part of 'sales_bloc.dart';

abstract class SalesEvent extends Equatable {
  const SalesEvent();
  @override
  List<Object?> get props => [];
}

class LoadDashboardEvent extends SalesEvent {}

class ChangeMonthEvent extends SalesEvent {
  final DateTime month;
  const ChangeMonthEvent(this.month);
  @override
  List<Object?> get props => [month];
}

class SaveSaleEvent extends SalesEvent {
  final SaleTransaction transaction;
  const SaveSaleEvent(this.transaction);
  @override
  List<Object?> get props => [transaction];
}
