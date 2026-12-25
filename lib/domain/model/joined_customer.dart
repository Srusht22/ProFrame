import '../pricing/extra_charge.dart';
import 'customer.dart';
import 'customer_discount.dart';
import 'payment.dart';
import 'receipt.dart';

/// [theirs] with everything recorded in [mine] that it does not have — the
/// payments and refunds, the discounts, the receipts and the extras — or
/// null where it has all of it already.
///
/// For a customer changed on two devices at once. Who they are is as
/// [theirs] says; **no money taken on either device is lost.** An entry is
/// the same one where its id *and* the moment it was made are the same: two
/// devices each count their own, so both may have called a payment
/// `PAY-20261225-0002`, and those are two payments. The second is given the
/// next number free, and its receipt goes with it.
Customer? joinedCustomer(Customer theirs, Customer mine) {
  var changed = false;

  var ledger = theirs.ledger;
  final renamed = <String, String>{};
  for (final t in mine.payments) {
    final same = theirs.payments.any(
      (k) => k.id == t.id && k.createdAt == t.createdAt,
    );
    if (same) continue;
    changed = true;
    var own = t;
    if (ledger.contains(t.id)) {
      final id = ledger.nextId(t.type, t.at);
      renamed[t.id] = id;
      own = PaymentTransaction.fromJson({
        ...t.toJson(),
        'id': id,
      }, customerId: t.customerId)!;
    }
    ledger = ledger.plus(own);
  }

  final discounts = [...theirs.discounts];
  for (final d in mine.discounts) {
    if (theirs.discounts.any((k) => k.id == d.id && k.at == d.at)) continue;
    changed = true;
    discounts.add(
      discounts.any((k) => k.id == d.id)
          ? CustomerDiscount.fromJson({
              ...d.toJson(),
              'id': discounts.nextDiscountId(d.at),
            })!
          : d,
    );
  }
  // The last one given is the one in force, whichever device gave it.
  discounts.sort((a, b) => a.at.compareTo(b.at));

  final receipts = [...theirs.receipts];
  for (final r in mine.receipts) {
    final of = renamed[r.transactionId] ?? r.transactionId;
    if (theirs.receipts.any((k) => k.transactionId == of)) continue;
    changed = true;
    receipts.add(
      of == r.transactionId
          ? r
          : Receipt.fromJson({
              ...r.toJson(),
              'transactionId': of,
            }, customerId: r.customerId)!,
    );
  }

  final extras = [...theirs.extras];
  for (final e in mine.extras) {
    if (theirs.extras.any(
      (k) => k.id == e.id && k.createdAt == e.createdAt,
    )) {
      continue;
    }
    changed = true;
    extras.add(
      extras.any((k) => k.id == e.id)
          ? ExtraCharge.fromJson({
              ...e.toJson(),
              'id': extras.nextExtraId(e.createdAt),
            })!
          : e,
    );
  }

  return changed
      ? theirs.copyWith(
          payments: ledger.transactions,
          discounts: discounts,
          receipts: receipts,
          extras: extras,
        )
      : null;
}
