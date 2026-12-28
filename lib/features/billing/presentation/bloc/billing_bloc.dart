import 'dart:math';

import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:uuid/uuid.dart';
import '../../../../core/utils/on_web.dart';
import '../../../../core/services/receipt_pdf_service.dart';
import '../../domain/entities/cart_item.dart';
import '../../data/held_sales_store.dart';
import '../../domain/entities/held_cart.dart';
import '../../../shop/domain/entities/shop.dart';
import '../../../staff/staff.dart';
import '../../../customers/domain/customer.dart';
import '../../../loyalty/loyalty.dart';
import '../../../sales/domain/entities/sale_points.dart';
import 'package:billing_app/features/product/domain/entities/product.dart';
import 'package:billing_app/features/product/domain/usecases/product_usecases.dart';
import 'package:billing_app/features/sales/domain/entities/sale_charge.dart';
import 'package:billing_app/features/sales/domain/entities/sale_item.dart';
import 'package:billing_app/features/sales/domain/entities/sale_transaction.dart';
import 'package:billing_app/features/sales/domain/usecases/sales_usecases.dart';
import '../../../../core/services/receipt_doc.dart';
import '../../../../core/utils/printer_helper.dart';
import '../../../../core/data/hive_database.dart';
import '../../../../core/l10n/l10n.dart';
import '../../../../core/utils/qty.dart';

part 'billing_event.dart';
part 'billing_state.dart';

class BillingBloc extends Bloc<BillingEvent, BillingState> {
  final GetProductByBarcodeUseCase getProductByBarcodeUseCase;
  final SaveSaleUseCase saveSaleUseCase;
  final AdjustStockUseCase adjustStockUseCase;
  final PrinterHelper _printer;
  final HeldSalesStore _held;

  BillingBloc({
    required GetProductByBarcodeUseCase getProductByBarcodeUseCase,
    required SaveSaleUseCase saveSaleUseCase,
    required AdjustStockUseCase adjustStockUseCase,
    PrinterHelper? printer,
    HeldSalesStore? heldSales,
  }) : this._(getProductByBarcodeUseCase, saveSaleUseCase, adjustStockUseCase,
            printer ?? PrinterHelper(), heldSales ?? HeldSalesStore());

  BillingBloc._(this.getProductByBarcodeUseCase, this.saveSaleUseCase,
      this.adjustStockUseCase, this._printer, this._held)
      // Starts with the sales put on hold before the app was closed.
      : super(BillingState(heldCarts: _held.load())) {
    on<ScanBarcodeEvent>(_onScanBarcode);
    on<AddProductToCartEvent>(_onAddProductToCart);
    on<RemoveProductFromCartEvent>(_onRemoveProductFromCart);
    on<UpdateQuantityEvent>(_onUpdateQuantity);
    on<ClearCartEvent>(_onClearCart);
    on<ApplyDiscountEvent>(_onApplyDiscount);
    on<PrintReceiptEvent>(_onPrintReceipt);
    on<ReprintReceiptEvent>(_onReprintReceipt);
    on<CompleteSaleEvent>(_onCompleteSale);
    on<HoldCartEvent>(_onHoldCart);
    on<ResumeHeldCartEvent>(_onResumeHeldCart);
    on<DiscardHeldCartEvent>(_onDiscardHeldCart);
    on<SetCustomerEvent>(_onSetCustomer);
    on<SetLinePackEvent>(_onSetLinePack);
    on<SetWholesaleEvent>(_onSetWholesale);
    on<UsePointsEvent>((event, emit) => emit(state.copyWith(
        pointsToUse: state.customer == null ? 0 : max(0, event.points),
        pointValue: LoyaltyStore.rules.value)));
    on<SetChargesEvent>(
        (event, emit) => emit(state.copyWith(charges: event.charges)));
  }

  @override
  void onChange(Change<BillingState> change) {
    super.onChange(change);
    if (change.nextState.heldCarts != change.currentState.heldCarts) {
      _held.save(change.nextState.heldCarts);
    }
  }

  void _onSetCustomer(SetCustomerEvent event, Emitter<BillingState> emit) {
    // Points belong to the person who was picked before.
    final points = event.customer?.id == state.customer?.id ? null : 0;
    emit(event.customer == null
        ? state.copyWith(clearCustomer: true, pointsToUse: 0)
        : state.copyWith(customer: event.customer, pointsToUse: points));
  }

  Future<void> _onScanBarcode(
      ScanBarcodeEvent event, Emitter<BillingState> emit) async {
    final result = await getProductByBarcodeUseCase(event.barcode);
    result.fold(
      (failure) =>
          emit(state.copyWith(error: tr('Product not found: {barcode}', {'barcode': event.barcode}))),
      (product) {
        add(AddProductToCartEvent(product));
      },
    );
  }

  void _onAddProductToCart(
      AddProductToCartEvent event, Emitter<BillingState> emit) {
    final cleanState = state.copyWith(clearError: true);
    final asPack = event.asPack && event.product.hasPack;
    final key = CartItem.keyFor(event.product.id, asPack: asPack);

    final existingIndex =
        cleanState.cartItems.indexWhere((item) => item.key == key);
    if (existingIndex >= 0) {
      final existingItem = cleanState.cartItems[existingIndex];
      final items = List<CartItem>.from(cleanState.cartItems);
      items[existingIndex] = existingItem.copyWith(
          quantity: roundQty(existingItem.quantity + event.quantity),
          clearAmount: true);
      emit(cleanState.copyWith(cartItems: items));
    } else {
      final newItem = CartItem(
        product: event.product,
        quantity: roundQty(event.quantity),
        asPack: asPack,
        wholesale: state.wholesale,
      );
      emit(cleanState.copyWith(cartItems: [...cleanState.cartItems, newItem]));
    }
  }

  void _onSetLinePack(SetLinePackEvent event, Emitter<BillingState> emit) {
    final index = state.cartItems.indexWhere((i) => i.key == event.key);
    if (index < 0) return;
    final line = state.cartItems[index];
    if (line.asPack == event.asPack || !line.product.hasPack) return;
    // Whole units go to whole packs and back: 1 piece becomes 1 box.
    final moved = line.copyWith(
      asPack: event.asPack,
      quantity: line.quantity.ceilToDouble().clamp(1, double.infinity),
      clearAmount: true,
    );
    final items = List<CartItem>.from(state.cartItems);
    final other = items.indexWhere((i) => i.key == moved.key);
    if (other >= 0) {
      items[other] = items[other].copyWith(
          quantity: roundQty(items[other].quantity + moved.quantity),
          clearAmount: true);
      items.removeAt(index);
    } else {
      items[index] = moved;
    }
    emit(state.copyWith(cartItems: items));
  }

  void _onSetWholesale(SetWholesaleEvent event, Emitter<BillingState> emit) {
    emit(state.copyWith(
      wholesale: event.wholesale,
      cartItems: [
        for (final i in state.cartItems)
          // A line sold by money keeps its money; the quantity follows.
          i.soldAmount != null
              ? () {
                  final repriced = i.copyWith(wholesale: event.wholesale);
                  return repriced.unitPrice > 0
                      ? repriced.copyWith(
                          quantity: roundQty(i.soldAmount! / repriced.unitPrice))
                      : repriced;
                }()
              : i.copyWith(wholesale: event.wholesale),
      ],
    ));
  }

  void _onRemoveProductFromCart(
      RemoveProductFromCartEvent event, Emitter<BillingState> emit) {
    final updatedList =
        state.cartItems.where((item) => item.key != event.key).toList();
    emit(state.copyWith(cartItems: updatedList));
  }

  void _onUpdateQuantity(
      UpdateQuantityEvent event, Emitter<BillingState> emit) {
    if (event.quantity <= 0) {
      add(RemoveProductFromCartEvent(event.key));
      return;
    }

    final index = state.cartItems.indexWhere((item) => item.key == event.key);
    if (index >= 0) {
      final items = List<CartItem>.from(state.cartItems);
      items[index] = items[index].copyWith(
        quantity: roundQty(event.quantity),
        soldAmount: event.amount == null ? null : roundMoney(event.amount!),
        clearAmount: event.amount == null,
      );
      emit(state.copyWith(cartItems: items));
    }
  }

  void _onClearCart(ClearCartEvent event, Emitter<BillingState> emit) {
    // Held sales belong to other customers and survive a cleared cart.
    emit(BillingState(heldCarts: state.heldCarts, lastSale: state.lastSale));
  }

  HeldCart _holdCurrent() => HeldCart(
        id: const Uuid().v4(),
        items: state.cartItems,
        discountPercent: state.discountPercent,
        heldAt: DateTime.now(),
        customer: state.customer,
        wholesale: state.wholesale,
        charges: state.charges,
        pointsToUse: state.pointsToUse,
        pointValue: state.pointValue,
      );

  void _onHoldCart(HoldCartEvent event, Emitter<BillingState> emit) {
    if (state.cartItems.isEmpty || state.isSaving) return;
    emit(BillingState(heldCarts: [...state.heldCarts, _holdCurrent()]));
  }

  /// Brings a held sale back. Whatever is in the cart right now is held in
  /// its place, so nothing is lost.
  void _onResumeHeldCart(
      ResumeHeldCartEvent event, Emitter<BillingState> emit) {
    if (state.isSaving) return;
    final held = state.heldCarts.where((c) => c.id == event.id).firstOrNull;
    if (held == null) return;
    final rest = state.heldCarts.where((c) => c.id != event.id).toList();
    if (state.cartItems.isNotEmpty) rest.add(_holdCurrent());
    emit(BillingState(
      cartItems: held.items,
      discountPercent: held.discountPercent,
      customer: held.customer,
      wholesale: held.wholesale,
      charges: held.charges,
      pointsToUse: held.pointsToUse,
      pointValue: held.pointValue,
      heldCarts: rest,
    ));
  }

  void _onDiscardHeldCart(
      DiscardHeldCartEvent event, Emitter<BillingState> emit) {
    emit(state.copyWith(
        heldCarts: state.heldCarts.where((c) => c.id != event.id).toList()));
  }

  void _onApplyDiscount(ApplyDiscountEvent event, Emitter<BillingState> emit) {
    emit(state.copyWith(discountPercent: event.percent.clamp(0, 100)));
  }

  Future<void> _onCompleteSale(
      CompleteSaleEvent event, Emitter<BillingState> emit) async {
    // A second tap while the first save is running (or before the cart is
    // cleared) must not record the sale twice.
    if (state.isSaving || state.saleCompleted || state.cartItems.isEmpty) {
      return;
    }
    final customer = state.customer;
    if (event.paymentMethod == SaleTransaction.payLater && customer == null) {
      emit(state.copyWith(error: tr('Choose a customer for Pay later')));
      emit(state.copyWith(clearError: true));
      return;
    }
    if (state.pointsUsed > event.pointsBalance) {
      // Used on another phone meanwhile, or taken off.
      emit(state.copyWith(
          pointsToUse: max(0, event.pointsBalance),
          error: tr('{name} has only {n} points now', {
            'name': customer?.name ?? '',
            'n': max(0, event.pointsBalance),
          })));
      emit(state.copyWith(clearError: true));
      return;
    }
    emit(state.copyWith(isSaving: true, clearError: true));

    try {
      final items = state.cartItems;
      final transaction = _cartAsSale(
        id: const Uuid().v4(),
        paymentMethod: event.paymentMethod,
        pointsBalance: event.pointsBalance,
      );

      await saveSaleUseCase(transaction);

      // Only the stock changes; the stored product is re-read so price or
      // name edits made while the item sat in the cart are kept.
      for (final item in items) {
        if (item.product.trackStock) {
          await adjustStockUseCase(
              StockAdjustment(item.product.id, -item.stockUse));
        }
      }

      emit(state.copyWith(
          isSaving: false, saleCompleted: true, lastSale: transaction));
    } catch (e) {
      emit(state.copyWith(isSaving: false, error: tr('Failed to save sale: {e}', {'e': e})));
      emit(state.copyWith(clearError: true));
    }
  }

  /// The cart as a sale made now.
  SaleTransaction _cartAsSale(
          {required String id,
          required String paymentMethod,
          int? pointsBalance}) =>
      SaleTransaction(
        id: id,
        dateTime: DateTime.now(),
        items: [
          for (final item in state.cartItems)
            SaleItem(
              productId: item.product.id,
              productName: item.product.name,
              price: item.unitPrice,
              quantity: item.quantity,
              total: item.total,
              costPrice: item.unitCost,
              unit: item.unitName,
              perUnit: item.perUnit,
            ),
        ],
        totalAmount: state.totalAmount,
        discountAmount: roundMoney(state.discountAmount + state.pointsDiscount),
        charges: state.charges,
        paymentMethod: paymentMethod,
        customerId: state.customer?.id,
        customerName: state.customer?.name,
        servedById: StaffSession.instance.current?.id,
        servedByName: StaffSession.instance.current?.name,
        points: _points(paymentMethod, pointsBalance),
      );

  /// What this sale does to the customer's points, or null for nothing.
  SalePoints? _points(String paymentMethod, int? balance) {
    if (state.customer == null) return null;
    final used = state.pointsUsed;
    final earned = LoyaltyStore.rules
        .pointsFor(state.itemsPayable - state.pointsDiscount, paymentMethod);
    if (used == 0 && earned == 0) return null;
    return SalePoints(
      earned: earned,
      used: used,
      value: state.pointsDiscount,
      balance: balance == null ? null : balance - used + earned,
    );
  }

  Future<void> _onPrintReceipt(
          PrintReceiptEvent event, Emitter<BillingState> emit) =>
      // No id, so no receipt number: the sale isn't recorded yet.
      _printSale(
          emit,
          _cartAsSale(id: '', paymentMethod: event.paymentMethod),
          event.shop);

  Future<void> _onReprintReceipt(
          ReprintReceiptEvent event, Emitter<BillingState> emit) =>
      _printSale(emit, event.sale, event.shop);

  Future<void> _printSale(
          Emitter<BillingState> emit, SaleTransaction sale, Shop shop) =>
      onComputer
          ? _printInBrowser(emit, sale, shop)
          : _printDoc(emit, ReceiptDoc.of(sale, shop));

  /// The browser's print window. Whether it printed isn't known.
  Future<void> _printInBrowser(
      Emitter<BillingState> emit, SaleTransaction sale, Shop shop) async {
    if (state.isPrinting) return;
    emit(state.copyWith(
        isPrinting: true, printSuccess: false, clearError: true));
    try {
      await browserPrint(sale, shop);
      emit(state.copyWith(isPrinting: false));
    } catch (e) {
      _emitPrintError(emit, tr('Print failed: {e}', {'e': e}));
    }
  }

  /// Replaced in tests.
  static Future<bool> Function(SaleTransaction sale, Shop shop) browserPrint =
      (sale, shop) => ReceiptPdfService().print(sale, shop);

  Future<void> _printDoc(Emitter<BillingState> emit, ReceiptDoc doc) => _print(
        emit,
        () => _printer.printReceipt(doc,
            width: ReceiptPaper.parse(
                    HiveDatabase.settingsBox.get(ReceiptPaper.settingKey))
                .chars),
      );

  /// Connects if needed, runs [job], and reports success only when the
  /// printer actually accepted the data.
  Future<void> _print(
      Emitter<BillingState> emit, Future<bool> Function() job) async {
    if (state.isPrinting) return;
    emit(state.copyWith(
        isPrinting: true, printSuccess: false, clearError: true));

    final savedMac = HiveDatabase.settingsBox.get('printer_mac') as String?;
    if (!await _printer.ensureConnected(savedMac)) {
      _emitPrintError(
        emit,
        savedMac == null
            ? tr('No printer set up. Connect one in Settings.')
            : tr('Could not connect to the printer. Is it switched on?'),
      );
      return;
    }

    try {
      if (await job()) {
        emit(state.copyWith(isPrinting: false, printSuccess: true));
      } else {
        _emitPrintError(emit,
            tr('The printer did not accept the receipt. Check paper and power.'));
      }
    } catch (e) {
      _emitPrintError(emit, tr('Print failed: {e}', {'e': e}));
    }
  }

  void _emitPrintError(Emitter<BillingState> emit, String message) {
    emit(state.copyWith(isPrinting: false, error: message));
    emit(state.copyWith(clearError: true));
  }
}
