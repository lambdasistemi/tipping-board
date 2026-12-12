use cardano/assets.{PolicyId, tokens}
use cardano/transaction.{Transaction}
use tip_policy

validator tip_asset(fee: Int) {
  mint(_redeemer: Data, policy_id: PolicyId, self: Transaction) {
    tip_policy.donation_covers(
      fee,
      tip_policy.units_minted(tokens(self.mint, policy_id)),
      self.treasury_donation,
    )
  }

  else(_) {
    fail
  }
}
