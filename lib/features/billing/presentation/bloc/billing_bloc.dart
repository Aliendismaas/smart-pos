import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:uuid/uuid.dart';
import '../../domain/entities/cart_item.dart';
import '../../domain/entities/held_cart.dart';
import '../../../staff/staff.dart';
import '../../../customers/domain/customer.dart';
import 'package:billing_app/features/product/domain/entities/product.dart';
import 'package:billing_app/features/product/domain/usecases/product_usecases.dart';
import 'package:billing_app/features/sales/domain/entities/sale_item.dart';
import 'package:billing_app/features/sales/domain/entities/sale_transaction.dart';
import 'package:billing_app/features/sales/domain/usecases/sales_usecases.dart';
import '../../../../core/utils/printer_helper.dart';
import '../../../../core/data/hive_database.dart';

part 'billing_event.dart';
part 'billing_state.dart';

class BillingBloc extends Bloc<BillingEvent, BillingState> {
  final GetProductByBarcodeUseCase getProductByBarcodeUseCase;
  final SaveSaleUseCase saveSaleUseCase;
  final AdjustStockUseCase adjustStockUseCase;
  final PrinterHelper _printer;

  BillingBloc({
    required this.getProductByBarcodeUseCase,
    required this.saveSaleUseCase,
    required this.adjustStockUseCase,
    PrinterHelper? printer,
  })  : _printer = printer ?? PrinterHelper(),
        super(const BillingState()) {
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
  }

  void _onSetCustomer(SetCustomerEvent event, Emitter<BillingState> emit) {
    emit(event.customer == null
        ? state.copyWith(clearCustomer: true)
        : state.copyWith(customer: event.customer));
  }

  Future<void> _onScanBarcode(
      ScanBarcodeEvent event, Emitter<BillingState> emit) async {
    final result = await getProductByBarcodeUseCase(event.barcode);
    result.fold(
      (failure) =>
          emit(state.copyWith(error: 'Product not found: ${event.barcode}')),
      (product) {
        add(AddProductToCartEvent(product));
      },
    );
  }

  void _onAddProductToCart(
      AddProductToCartEvent event, Emitter<BillingState> emit) {
    final cleanState = state.copyWith(clearError: true);

    final existingIndex = cleanState.cartItems
        .indexWhere((item) => item.product.id == event.product.id);
    if (existingIndex >= 0) {
      final existingItem = cleanState.cartItems[existingIndex];
      final items = List<CartItem>.from(cleanState.cartItems);
      items[existingIndex] =
          existingItem.copyWith(quantity: existingItem.quantity + 1);
      emit(cleanState.copyWith(cartItems: items));
    } else {
      final newItem = CartItem(product: event.product);
      emit(cleanState.copyWith(cartItems: [...cleanState.cartItems, newItem]));
    }
  }

  void _onRemoveProductFromCart(
      RemoveProductFromCartEvent event, Emitter<BillingState> emit) {
    final updatedList = state.cartItems
        .where((item) => item.product.id != event.productId)
        .toList();
    emit(state.copyWith(cartItems: updatedList));
  }

  void _onUpdateQuantity(
      UpdateQuantityEvent event, Emitter<BillingState> emit) {
    if (event.quantity <= 0) {
      add(RemoveProductFromCartEvent(event.productId));
      return;
    }

    final index = state.cartItems
        .indexWhere((item) => item.product.id == event.productId);
    if (index >= 0) {
      final items = List<CartItem>.from(state.cartItems);
      items[index] = items[index].copyWith(quantity: event.quantity);
      emit(state.copyWith(cartItems: items));
    }
  }

  void _onClearCart(ClearCartEvent event, Emitter<BillingState> emit) {
    // Held sales belong to other customers and survive a cleared cart.
    emit(BillingState(heldCarts: state.heldCarts));
  }

  HeldCart _holdCurrent() => HeldCart(
        id: const Uuid().v4(),
        items: state.cartItems,
        discountPercent: state.discountPercent,
        heldAt: DateTime.now(),
        customer: state.customer,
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
      emit(state.copyWith(error: 'Choose a customer for Pay later'));
      emit(state.copyWith(clearError: true));
      return;
    }
    emit(state.copyWith(isSaving: true, clearError: true));

    try {
      final items = state.cartItems;
      final transaction = SaleTransaction(
        id: const Uuid().v4(),
        dateTime: DateTime.now(),
        items: items
            .map((item) => SaleItem(
                  productId: item.product.id,
                  productName: item.product.name,
                  price: item.product.price,
                  quantity: item.quantity,
                  total: item.total,
                  costPrice: item.product.costPrice,
                ))
            .toList(),
        totalAmount: state.totalAmount,
        discountAmount: state.discountAmount,
        paymentMethod: event.paymentMethod,
        customerId: customer?.id,
        customerName: customer?.name,
        servedById: StaffSession.instance.current?.id,
        servedByName: StaffSession.instance.current?.name,
      );

      await saveSaleUseCase(transaction);

      // Only the stock changes; the stored product is re-read so price or
      // name edits made while the item sat in the cart are kept.
      for (final item in items) {
        if (item.product.trackStock) {
          await adjustStockUseCase(
              StockAdjustment(item.product.id, -item.quantity));
        }
      }

      emit(state.copyWith(isSaving: false, saleCompleted: true));
    } catch (e) {
      emit(state.copyWith(isSaving: false, error: 'Failed to save sale: $e'));
      emit(state.copyWith(clearError: true));
    }
  }

  Future<void> _onPrintReceipt(
      PrintReceiptEvent event, Emitter<BillingState> emit) {
    final items = state.cartItems
        .map((item) => {
              'name': item.product.name,
              'qty': item.quantity,
              'price': item.product.price,
              'total': item.total,
            })
        .toList();
    final discount = state.discountAmount;
    final total = state.totalAmount;

    return _print(
      emit,
      () => _printer.printReceipt(
        shopName: event.shopName,
        address1: event.address1,
        address2: event.address2,
        phone: event.phone,
        items: items,
        discount: discount,
        total: total,
        paymentMethod: event.paymentMethod,
        footer: event.footer,
        servedBy: StaffSession.instance.current?.name,
      ),
    );
  }

  Future<void> _onReprintReceipt(
      ReprintReceiptEvent event, Emitter<BillingState> emit) {
    final sale = event.sale;
    final items = sale.items
        .map((item) => {
              'name': item.productName,
              'qty': item.quantity,
              'price': item.price,
              'total': item.total,
            })
        .toList();

    return _print(
      emit,
      () => _printer.printReceipt(
        shopName: event.shopName,
        address1: event.address1,
        address2: event.address2,
        phone: event.phone,
        items: items,
        discount: sale.discountAmount,
        total: sale.totalAmount,
        paymentMethod: sale.paymentMethod,
        footer: event.footer,
        dateTime: sale.dateTime,
        receiptNumber: sale.receiptNumber,
        servedBy: sale.servedByName,
      ),
    );
  }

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
            ? 'No printer set up. Connect one in Settings.'
            : 'Could not connect to the printer. Is it switched on?',
      );
      return;
    }

    try {
      if (await job()) {
        emit(state.copyWith(isPrinting: false, printSuccess: true));
      } else {
        _emitPrintError(emit,
            'The printer did not accept the receipt. Check paper and power.');
      }
    } catch (e) {
      _emitPrintError(emit, 'Print failed: $e');
    }
  }

  void _emitPrintError(Emitter<BillingState> emit, String message) {
    emit(state.copyWith(isPrinting: false, error: message));
    emit(state.copyWith(clearError: true));
  }
}
