use aiken/builtin
use aiken/collection/list
use aiken/fuzz
use cardano/assets.{PolicyId, Value, add, zero}
use cardano/transaction.{Transaction, placeholder}
use tip_asset

const policy: PolicyId =
  #"e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1"

const other_policy: PolicyId =
  #"0202020202020202020202020202020202020202020202020202020202"

fn minted(mint: List<(ByteArray, Int)>) -> Value {
  list.foldl(
    mint,
    zero,
    fn(entry, total) {
      let (name, quantity) = entry
      add(total, policy, name, quantity)
    },
  )
}

fn verdict(
  fee: Int,
  mint: List<(ByteArray, Int)>,
  donation: Option<Int>,
) -> Bool {
  let transaction =
    Transaction { ..placeholder, mint: minted(mint), treasury_donation: donation }
  tip_asset.tip_asset.mint(fee, builtin.i_data(0), policy, transaction)
}

test paying_the_fee_for_the_units_is_accepted(
  case via fuzz.tuple4(
    fuzz.int_between(0, 10_000_000),
    fuzz.int_between(1, 30),
    fuzz.int_between(0, 5_000_000),
    fuzz.bytearray_between(0, 32),
  ),
) {
  let (fee, units, extra, name) = case
  verdict(fee, [(name, units)], Some(fee * units + extra))
}

test paying_less_than_the_fee_for_the_units_is_refused(
  case via fuzz.tuple4(
    fuzz.int_between(1, 10_000_000),
    fuzz.int_between(1, 30),
    fuzz.int_between(1, 10_000_000),
    fuzz.bytearray_between(0, 32),
  ),
) {
  let (fee, units, short, name) = case
  let owed = fee * units
  let paid =
    if short > owed {
      0
    } else {
      owed - short
    }
  !verdict(fee, [(name, units)], Some(paid))
}

test burning_is_free(
  case via fuzz.tuple4(
    fuzz.int_between(0, 10_000_000),
    fuzz.int_between(1, 30),
    fuzz.int_between(0, 10_000_000),
    fuzz.bytearray_between(0, 32),
  ),
) {
  let (fee, units, donation, name) = case
  verdict(fee, [(name, -units)], None) && verdict(
    fee,
    [(name, -units)],
    Some(donation),
  )
}

test names_are_not_judged(
  case via fuzz.tuple5(
    fuzz.int_between(0, 1_000_000),
    fuzz.int_between(1, 30),
    fuzz.int_between(0, 30_000_000),
    fuzz.bytearray_between(0, 32),
    fuzz.bytearray_between(0, 32),
  ),
) {
  let (fee, units, donation, left, right) = case
  verdict(fee, [(left, units)], Some(donation)) == verdict(
    fee,
    [(right, units)],
    Some(donation),
  )
}

test burned_units_do_not_offset_minted_units(
  case via fuzz.tuple4(
    fuzz.int_between(0, 1_000_000),
    fuzz.int_between(1, 30),
    fuzz.int_between(1, 30),
    fuzz.int_between(0, 30_000_000),
  ),
) {
  let (fee, units, burned, donation) = case
  verdict(fee, [(#"01", units), (#"02", -burned)], Some(donation)) == verdict(
    fee,
    [(#"01", units)],
    Some(donation),
  )
}

test units_of_other_policies_do_not_count(
  case via fuzz.tuple(
    fuzz.int_between(1, 1_000_000),
    fuzz.int_between(1, 30),
  ),
) {
  let (fee, units) = case
  let transaction =
    Transaction {
      ..placeholder,
      mint: add(zero, other_policy, #"01", units),
      treasury_donation: None,
    }
  tip_asset.tip_asset.mint(fee, builtin.i_data(0), policy, transaction)
}

test cost_1_tip() {
  verdict(1_000_000, [(#"01", 1)], Some(1_000_000))
}

test cost_3_tips() {
  verdict(
    1_000_000,
    [(#"01", 1), (#"02", 1), (#"03", 1)],
    Some(3_000_000),
  )
}

test cost_10_tips() {
  verdict(
    1_000_000,
    [
      (#"01", 1),
      (#"02", 1),
      (#"03", 1),
      (#"04", 1),
      (#"05", 1),
      (#"06", 1),
      (#"07", 1),
      (#"08", 1),
      (#"09", 1),
      (#"0a", 1),
    ],
    Some(10_000_000),
  )
}

test setup_1_tip() {
  minted([(#"01", 1)]) != zero
}

test setup_3_tips() {
  minted([(#"01", 1), (#"02", 1), (#"03", 1)]) != zero
}

test setup_10_tips() {
  minted(
    [
      (#"01", 1),
      (#"02", 1),
      (#"03", 1),
      (#"04", 1),
      (#"05", 1),
      (#"06", 1),
      (#"07", 1),
      (#"08", 1),
      (#"09", 1),
      (#"0a", 1),
    ],
  ) != zero
}
