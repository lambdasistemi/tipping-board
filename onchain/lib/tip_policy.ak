use aiken/collection/dict.{Dict}
use aiken/option
use cardano/assets.{AssetName}

pub fn units_minted(minted: Dict<AssetName, Int>) -> Int {
  dict.foldl(
    minted,
    0,
    fn(_name, quantity, total) {
      if quantity > 0 {
        total + quantity
      } else {
        total
      }
    },
  )
}

pub fn donation_covers(fee: Int, units: Int, donation: Option<Int>) -> Bool {
  fee * units <= option.or_else(donation, 0)
}
