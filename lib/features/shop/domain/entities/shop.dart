import 'package:equatable/equatable.dart';

class Shop extends Equatable {
  final String name;
  final String addressLine1;
  final String addressLine2;
  final String phoneNumber;
  final String upiId;
  final String footerText;

  /// What the shop sells, e.g. 'Grocery' (see BusinessTypes); '' = not set.
  final String businessType;

  /// Ways to pay offered at checkout besides cash, using the values stored
  /// on sales ('Mobile Money', 'Card', 'Bank transfer', 'Pay later').
  /// Null = not chosen yet, so every method is offered.
  final List<String>? paymentMethods;

  /// Mobile money networks the shop takes, with its Lipa number for each
  /// ('' when the number isn't given), e.g. {'M-Pesa': '123456'}.
  final Map<String, String> lipaNumbers;

  final bool vatRegistered;
  final String tin;
  final String vrn;

  /// How receipts look: the name of a ReceiptLayout; '' = the first one.
  final String receiptLayout;

  /// Parts left off receipts: the names of ReceiptParts.
  final List<String> receiptHidden;

  /// Tanzania's standard VAT rate. Shop prices include it.
  static const double vatRate = 0.18;

  const Shop({
    this.name = '',
    this.addressLine1 = '',
    this.addressLine2 = '',
    this.phoneNumber = '',
    this.upiId = '',
    this.footerText = '',
    this.businessType = '',
    this.paymentMethods,
    this.lipaNumbers = const {},
    this.vatRegistered = false,
    this.tin = '',
    this.vrn = '',
    this.receiptLayout = '',
    this.receiptHidden = const [],
  });

  /// Whether checkout should offer [method] ('Cash' always).
  bool accepts(String method) =>
      method == 'Cash' ||
      paymentMethods == null ||
      paymentMethods!.contains(method);

  /// VAT contained in a VAT-inclusive [total]; 0 when not registered.
  double vatIn(double total) =>
      vatRegistered ? total * vatRate / (1 + vatRate) : 0;

  Shop copyWith({
    String? name,
    String? addressLine1,
    String? addressLine2,
    String? phoneNumber,
    String? upiId,
    String? footerText,
    String? businessType,
    List<String>? paymentMethods,
    Map<String, String>? lipaNumbers,
    bool? vatRegistered,
    String? tin,
    String? vrn,
    String? receiptLayout,
    List<String>? receiptHidden,
  }) {
    return Shop(
      name: name ?? this.name,
      addressLine1: addressLine1 ?? this.addressLine1,
      addressLine2: addressLine2 ?? this.addressLine2,
      phoneNumber: phoneNumber ?? this.phoneNumber,
      upiId: upiId ?? this.upiId,
      footerText: footerText ?? this.footerText,
      businessType: businessType ?? this.businessType,
      paymentMethods: paymentMethods ?? this.paymentMethods,
      lipaNumbers: lipaNumbers ?? this.lipaNumbers,
      vatRegistered: vatRegistered ?? this.vatRegistered,
      tin: tin ?? this.tin,
      vrn: vrn ?? this.vrn,
      receiptLayout: receiptLayout ?? this.receiptLayout,
      receiptHidden: receiptHidden ?? this.receiptHidden,
    );
  }

  @override
  List<Object?> get props => [
        name,
        addressLine1,
        addressLine2,
        phoneNumber,
        upiId,
        footerText,
        businessType,
        paymentMethods,
        lipaNumbers,
        vatRegistered,
        tin,
        vrn,
        receiptLayout,
        receiptHidden,
      ];
}
