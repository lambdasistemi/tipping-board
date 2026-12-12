use aiken/builtin
use aiken/collection/list
use cardano/assets.{PolicyId, Value, add, zero}
use cardano/transaction.{Transaction, placeholder}
use tip_asset

const policy: PolicyId =
  #"e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1"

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

fn verdict(fee: Int, mint: List<(ByteArray, Int)>, donation: Option<Int>) -> Bool {
  let transaction =
    Transaction { ..placeholder, mint: minted(mint), treasury_donation: donation }
  tip_asset.tip_asset.mint(fee, builtin.i_data(0), policy, transaction)
}

test story_001_post_one_tip() {
  verdict(1000000, [(#"746970", 1)], Some(1000000)) == True
}

test story_002_post_one_tip_overpaying() {
  verdict(1000000, [(#"746970", 1)], Some(1000007)) == True
}

test story_003_post_one_tip_one_lovelace_short() {
  verdict(1000000, [(#"746970", 1)], Some(999999)) == False
}

test story_004_post_one_tip_without_a_donation_field() {
  verdict(1000000, [(#"746970", 1)], None) == False
}

test story_005_post_three_tips_paying_two_fees() {
  verdict(1000000, [(#"61", 1), (#"62", 1), (#"63", 1)], Some(2000000)) == False
}

test story_006_post_three_tips_paying_three_fees() {
  verdict(1000000, [(#"61", 1), (#"62", 1), (#"63", 1)], Some(3000000)) == True
}

test story_007_post_three_tips_under_one_name_paying_two_fees() {
  verdict(1000000, [(#"746970", 3)], Some(2000000)) == False
}

test story_008_post_three_tips_under_one_name_paying_three_fees() {
  verdict(1000000, [(#"746970", 3)], Some(3000000)) == True
}

test story_009_burn_one_tip_without_a_donation() {
  verdict(1000000, [(#"746970", -1)], None) == True
}

test story_010_burn_one_tip_with_a_donation() {
  verdict(1000000, [(#"746970", -1)], Some(5)) == True
}

test story_011_burn_two_and_post_one_paying_the_fee() {
  verdict(1000000, [(#"6f6c64", -2), (#"6e6577", 1)], Some(1000000)) == True
}

test story_012_burn_two_and_post_one_one_lovelace_short() {
  verdict(1000000, [(#"6f6c64", -2), (#"6e6577", 1)], Some(999999)) == False
}

test story_013_a_free_tip_board_posts_without_a_donation() {
  verdict(0, [(#"61", 1), (#"62", 4)], None) == True
}

test story_014_a_free_tip_board_posts_with_a_donation() {
  verdict(0, [(#"61", 1)], Some(3)) == True
}

test story_015_post_under_an_empty_name() {
  verdict(1000000, [(#"", 1)], Some(1000000)) == True
}

test story_016_post_under_a_short_name() {
  verdict(1000000, [(#"74", 1)], Some(1000000)) == True
}

test story_017_post_under_a_name_of_thirty_two_bytes() {
  verdict(1000000, [(#"6162636465666768696a6b6c6d6e6f707172737475767778797a303132333435", 1)], Some(1000000)) == True
}

test story_018_post_under_an_empty_name_one_lovelace_short() {
  verdict(1000000, [(#"", 1)], Some(999999)) == False
}

test grid_019_case() {
  verdict(0, [(#"6e616d6530", 1)], None) == True
}

test grid_020_case() {
  verdict(0, [(#"6e616d6530", 1)], Some(0)) == True
}

test grid_021_case() {
  verdict(0, [(#"6e616d6530", 1)], Some(1)) == True
}

test grid_022_case() {
  verdict(0, [(#"6e616d6530", 1)], Some(7)) == True
}

test grid_023_case() {
  verdict(0, [(#"6e616d6530", 2)], None) == True
}

test grid_024_case() {
  verdict(0, [(#"6e616d6530", 2)], Some(0)) == True
}

test grid_025_case() {
  verdict(0, [(#"6e616d6530", 2)], Some(1)) == True
}

test grid_026_case() {
  verdict(0, [(#"6e616d6530", 2)], Some(7)) == True
}

test grid_027_case() {
  verdict(0, [(#"6e616d6530", 3)], None) == True
}

test grid_028_case() {
  verdict(0, [(#"6e616d6530", 3)], Some(0)) == True
}

test grid_029_case() {
  verdict(0, [(#"6e616d6530", 3)], Some(1)) == True
}

test grid_030_case() {
  verdict(0, [(#"6e616d6530", 3)], Some(7)) == True
}

test grid_031_case() {
  verdict(0, [(#"6e616d6530", 10)], None) == True
}

test grid_032_case() {
  verdict(0, [(#"6e616d6530", 10)], Some(0)) == True
}

test grid_033_case() {
  verdict(0, [(#"6e616d6530", 10)], Some(1)) == True
}

test grid_034_case() {
  verdict(0, [(#"6e616d6530", 10)], Some(7)) == True
}

test grid_035_case() {
  verdict(0, [(#"6e616d6530", -1)], None) == True
}

test grid_036_case() {
  verdict(0, [(#"6e616d6530", -1)], Some(0)) == True
}

test grid_037_case() {
  verdict(0, [(#"6e616d6530", -1)], Some(1)) == True
}

test grid_038_case() {
  verdict(0, [(#"6e616d6530", -1)], Some(7)) == True
}

test grid_039_case() {
  verdict(0, [(#"6e616d6530", -3)], None) == True
}

test grid_040_case() {
  verdict(0, [(#"6e616d6530", -3)], Some(0)) == True
}

test grid_041_case() {
  verdict(0, [(#"6e616d6530", -3)], Some(1)) == True
}

test grid_042_case() {
  verdict(0, [(#"6e616d6530", -3)], Some(7)) == True
}

test grid_043_case() {
  verdict(0, [(#"6e616d6530", 1), (#"6e616d6531", 1)], None) == True
}

test grid_044_case() {
  verdict(0, [(#"6e616d6530", 1), (#"6e616d6531", 1)], Some(0)) == True
}

test grid_045_case() {
  verdict(0, [(#"6e616d6530", 1), (#"6e616d6531", 1)], Some(1)) == True
}

test grid_046_case() {
  verdict(0, [(#"6e616d6530", 1), (#"6e616d6531", 1)], Some(7)) == True
}

test grid_047_case() {
  verdict(0, [(#"6e616d6530", 1), (#"6e616d6531", 1), (#"6e616d6532", 1)], None) == True
}

test grid_048_case() {
  verdict(0, [(#"6e616d6530", 1), (#"6e616d6531", 1), (#"6e616d6532", 1)], Some(0)) == True
}

test grid_049_case() {
  verdict(0, [(#"6e616d6530", 1), (#"6e616d6531", 1), (#"6e616d6532", 1)], Some(1)) == True
}

test grid_050_case() {
  verdict(0, [(#"6e616d6530", 1), (#"6e616d6531", 1), (#"6e616d6532", 1)], Some(7)) == True
}

test grid_051_case() {
  verdict(0, [(#"6e616d6530", 2), (#"6e616d6531", 1)], None) == True
}

test grid_052_case() {
  verdict(0, [(#"6e616d6530", 2), (#"6e616d6531", 1)], Some(0)) == True
}

test grid_053_case() {
  verdict(0, [(#"6e616d6530", 2), (#"6e616d6531", 1)], Some(1)) == True
}

test grid_054_case() {
  verdict(0, [(#"6e616d6530", 2), (#"6e616d6531", 1)], Some(7)) == True
}

test grid_055_case() {
  verdict(0, [(#"6e616d6530", 1), (#"6e616d6531", -1)], None) == True
}

test grid_056_case() {
  verdict(0, [(#"6e616d6530", 1), (#"6e616d6531", -1)], Some(0)) == True
}

test grid_057_case() {
  verdict(0, [(#"6e616d6530", 1), (#"6e616d6531", -1)], Some(1)) == True
}

test grid_058_case() {
  verdict(0, [(#"6e616d6530", 1), (#"6e616d6531", -1)], Some(7)) == True
}

test grid_059_case() {
  verdict(0, [(#"6e616d6530", 2), (#"6e616d6531", -3)], None) == True
}

test grid_060_case() {
  verdict(0, [(#"6e616d6530", 2), (#"6e616d6531", -3)], Some(0)) == True
}

test grid_061_case() {
  verdict(0, [(#"6e616d6530", 2), (#"6e616d6531", -3)], Some(1)) == True
}

test grid_062_case() {
  verdict(0, [(#"6e616d6530", 2), (#"6e616d6531", -3)], Some(7)) == True
}

test grid_063_case() {
  verdict(0, [(#"6e616d6530", 3), (#"6e616d6531", -2)], None) == True
}

test grid_064_case() {
  verdict(0, [(#"6e616d6530", 3), (#"6e616d6531", -2)], Some(0)) == True
}

test grid_065_case() {
  verdict(0, [(#"6e616d6530", 3), (#"6e616d6531", -2)], Some(1)) == True
}

test grid_066_case() {
  verdict(0, [(#"6e616d6530", 3), (#"6e616d6531", -2)], Some(7)) == True
}

test grid_067_case() {
  verdict(0, [(#"6e616d6530", -1), (#"6e616d6531", -1)], None) == True
}

test grid_068_case() {
  verdict(0, [(#"6e616d6530", -1), (#"6e616d6531", -1)], Some(0)) == True
}

test grid_069_case() {
  verdict(0, [(#"6e616d6530", -1), (#"6e616d6531", -1)], Some(1)) == True
}

test grid_070_case() {
  verdict(0, [(#"6e616d6530", -1), (#"6e616d6531", -1)], Some(7)) == True
}

test grid_071_case() {
  verdict(0, [(#"6e616d6530", 5), (#"6e616d6531", 1), (#"6e616d6532", -4)], None) == True
}

test grid_072_case() {
  verdict(0, [(#"6e616d6530", 5), (#"6e616d6531", 1), (#"6e616d6532", -4)], Some(0)) == True
}

test grid_073_case() {
  verdict(0, [(#"6e616d6530", 5), (#"6e616d6531", 1), (#"6e616d6532", -4)], Some(1)) == True
}

test grid_074_case() {
  verdict(0, [(#"6e616d6530", 5), (#"6e616d6531", 1), (#"6e616d6532", -4)], Some(7)) == True
}

test grid_075_case() {
  verdict(1, [(#"6e616d6530", 1)], None) == False
}

test grid_076_case() {
  verdict(1, [(#"6e616d6530", 1)], Some(0)) == False
}

test grid_077_case() {
  verdict(1, [(#"6e616d6530", 1)], Some(1)) == True
}

test grid_078_case() {
  verdict(1, [(#"6e616d6530", 1)], Some(2)) == True
}

test grid_079_case() {
  verdict(1, [(#"6e616d6530", 1)], Some(8)) == True
}

test grid_080_case() {
  verdict(1, [(#"6e616d6530", 2)], None) == False
}

test grid_081_case() {
  verdict(1, [(#"6e616d6530", 2)], Some(0)) == False
}

test grid_082_case() {
  verdict(1, [(#"6e616d6530", 2)], Some(1)) == False
}

test grid_083_case() {
  verdict(1, [(#"6e616d6530", 2)], Some(2)) == True
}

test grid_084_case() {
  verdict(1, [(#"6e616d6530", 2)], Some(3)) == True
}

test grid_085_case() {
  verdict(1, [(#"6e616d6530", 2)], Some(9)) == True
}

test grid_086_case() {
  verdict(1, [(#"6e616d6530", 3)], None) == False
}

test grid_087_case() {
  verdict(1, [(#"6e616d6530", 3)], Some(0)) == False
}

test grid_088_case() {
  verdict(1, [(#"6e616d6530", 3)], Some(2)) == False
}

test grid_089_case() {
  verdict(1, [(#"6e616d6530", 3)], Some(3)) == True
}

test grid_090_case() {
  verdict(1, [(#"6e616d6530", 3)], Some(4)) == True
}

test grid_091_case() {
  verdict(1, [(#"6e616d6530", 3)], Some(10)) == True
}

test grid_092_case() {
  verdict(1, [(#"6e616d6530", 10)], None) == False
}

test grid_093_case() {
  verdict(1, [(#"6e616d6530", 10)], Some(0)) == False
}

test grid_094_case() {
  verdict(1, [(#"6e616d6530", 10)], Some(9)) == False
}

test grid_095_case() {
  verdict(1, [(#"6e616d6530", 10)], Some(10)) == True
}

test grid_096_case() {
  verdict(1, [(#"6e616d6530", 10)], Some(11)) == True
}

test grid_097_case() {
  verdict(1, [(#"6e616d6530", 10)], Some(17)) == True
}

test grid_098_case() {
  verdict(1, [(#"6e616d6530", -1)], None) == True
}

test grid_099_case() {
  verdict(1, [(#"6e616d6530", -1)], Some(0)) == True
}

test grid_100_case() {
  verdict(1, [(#"6e616d6530", -1)], Some(1)) == True
}

test grid_101_case() {
  verdict(1, [(#"6e616d6530", -1)], Some(7)) == True
}

test grid_102_case() {
  verdict(1, [(#"6e616d6530", -3)], None) == True
}

test grid_103_case() {
  verdict(1, [(#"6e616d6530", -3)], Some(0)) == True
}

test grid_104_case() {
  verdict(1, [(#"6e616d6530", -3)], Some(1)) == True
}

test grid_105_case() {
  verdict(1, [(#"6e616d6530", -3)], Some(7)) == True
}

test grid_106_case() {
  verdict(1, [(#"6e616d6530", 1), (#"6e616d6531", 1)], None) == False
}

test grid_107_case() {
  verdict(1, [(#"6e616d6530", 1), (#"6e616d6531", 1)], Some(0)) == False
}

test grid_108_case() {
  verdict(1, [(#"6e616d6530", 1), (#"6e616d6531", 1)], Some(1)) == False
}

test grid_109_case() {
  verdict(1, [(#"6e616d6530", 1), (#"6e616d6531", 1)], Some(2)) == True
}

test grid_110_case() {
  verdict(1, [(#"6e616d6530", 1), (#"6e616d6531", 1)], Some(3)) == True
}

test grid_111_case() {
  verdict(1, [(#"6e616d6530", 1), (#"6e616d6531", 1)], Some(9)) == True
}

test grid_112_case() {
  verdict(1, [(#"6e616d6530", 1), (#"6e616d6531", 1), (#"6e616d6532", 1)], None) == False
}

test grid_113_case() {
  verdict(1, [(#"6e616d6530", 1), (#"6e616d6531", 1), (#"6e616d6532", 1)], Some(0)) == False
}

test grid_114_case() {
  verdict(1, [(#"6e616d6530", 1), (#"6e616d6531", 1), (#"6e616d6532", 1)], Some(2)) == False
}

test grid_115_case() {
  verdict(1, [(#"6e616d6530", 1), (#"6e616d6531", 1), (#"6e616d6532", 1)], Some(3)) == True
}

test grid_116_case() {
  verdict(1, [(#"6e616d6530", 1), (#"6e616d6531", 1), (#"6e616d6532", 1)], Some(4)) == True
}

test grid_117_case() {
  verdict(1, [(#"6e616d6530", 1), (#"6e616d6531", 1), (#"6e616d6532", 1)], Some(10)) == True
}

test grid_118_case() {
  verdict(1, [(#"6e616d6530", 2), (#"6e616d6531", 1)], None) == False
}

test grid_119_case() {
  verdict(1, [(#"6e616d6530", 2), (#"6e616d6531", 1)], Some(0)) == False
}

test grid_120_case() {
  verdict(1, [(#"6e616d6530", 2), (#"6e616d6531", 1)], Some(2)) == False
}

test grid_121_case() {
  verdict(1, [(#"6e616d6530", 2), (#"6e616d6531", 1)], Some(3)) == True
}

test grid_122_case() {
  verdict(1, [(#"6e616d6530", 2), (#"6e616d6531", 1)], Some(4)) == True
}

test grid_123_case() {
  verdict(1, [(#"6e616d6530", 2), (#"6e616d6531", 1)], Some(10)) == True
}

test grid_124_case() {
  verdict(1, [(#"6e616d6530", 1), (#"6e616d6531", -1)], None) == False
}

test grid_125_case() {
  verdict(1, [(#"6e616d6530", 1), (#"6e616d6531", -1)], Some(0)) == False
}

test grid_126_case() {
  verdict(1, [(#"6e616d6530", 1), (#"6e616d6531", -1)], Some(1)) == True
}

test grid_127_case() {
  verdict(1, [(#"6e616d6530", 1), (#"6e616d6531", -1)], Some(2)) == True
}

test grid_128_case() {
  verdict(1, [(#"6e616d6530", 1), (#"6e616d6531", -1)], Some(8)) == True
}

test grid_129_case() {
  verdict(1, [(#"6e616d6530", 2), (#"6e616d6531", -3)], None) == False
}

test grid_130_case() {
  verdict(1, [(#"6e616d6530", 2), (#"6e616d6531", -3)], Some(0)) == False
}

test grid_131_case() {
  verdict(1, [(#"6e616d6530", 2), (#"6e616d6531", -3)], Some(1)) == False
}

test grid_132_case() {
  verdict(1, [(#"6e616d6530", 2), (#"6e616d6531", -3)], Some(2)) == True
}

test grid_133_case() {
  verdict(1, [(#"6e616d6530", 2), (#"6e616d6531", -3)], Some(3)) == True
}

test grid_134_case() {
  verdict(1, [(#"6e616d6530", 2), (#"6e616d6531", -3)], Some(9)) == True
}

test grid_135_case() {
  verdict(1, [(#"6e616d6530", 3), (#"6e616d6531", -2)], None) == False
}

test grid_136_case() {
  verdict(1, [(#"6e616d6530", 3), (#"6e616d6531", -2)], Some(0)) == False
}

test grid_137_case() {
  verdict(1, [(#"6e616d6530", 3), (#"6e616d6531", -2)], Some(2)) == False
}

test grid_138_case() {
  verdict(1, [(#"6e616d6530", 3), (#"6e616d6531", -2)], Some(3)) == True
}

test grid_139_case() {
  verdict(1, [(#"6e616d6530", 3), (#"6e616d6531", -2)], Some(4)) == True
}

test grid_140_case() {
  verdict(1, [(#"6e616d6530", 3), (#"6e616d6531", -2)], Some(10)) == True
}

test grid_141_case() {
  verdict(1, [(#"6e616d6530", -1), (#"6e616d6531", -1)], None) == True
}

test grid_142_case() {
  verdict(1, [(#"6e616d6530", -1), (#"6e616d6531", -1)], Some(0)) == True
}

test grid_143_case() {
  verdict(1, [(#"6e616d6530", -1), (#"6e616d6531", -1)], Some(1)) == True
}

test grid_144_case() {
  verdict(1, [(#"6e616d6530", -1), (#"6e616d6531", -1)], Some(7)) == True
}

test grid_145_case() {
  verdict(1, [(#"6e616d6530", 5), (#"6e616d6531", 1), (#"6e616d6532", -4)], None) == False
}

test grid_146_case() {
  verdict(1, [(#"6e616d6530", 5), (#"6e616d6531", 1), (#"6e616d6532", -4)], Some(0)) == False
}

test grid_147_case() {
  verdict(1, [(#"6e616d6530", 5), (#"6e616d6531", 1), (#"6e616d6532", -4)], Some(5)) == False
}

test grid_148_case() {
  verdict(1, [(#"6e616d6530", 5), (#"6e616d6531", 1), (#"6e616d6532", -4)], Some(6)) == True
}

test grid_149_case() {
  verdict(1, [(#"6e616d6530", 5), (#"6e616d6531", 1), (#"6e616d6532", -4)], Some(7)) == True
}

test grid_150_case() {
  verdict(1, [(#"6e616d6530", 5), (#"6e616d6531", 1), (#"6e616d6532", -4)], Some(13)) == True
}

test grid_151_case() {
  verdict(1000000, [(#"6e616d6530", 1)], None) == False
}

test grid_152_case() {
  verdict(1000000, [(#"6e616d6530", 1)], Some(0)) == False
}

test grid_153_case() {
  verdict(1000000, [(#"6e616d6530", 1)], Some(999999)) == False
}

test grid_154_case() {
  verdict(1000000, [(#"6e616d6530", 1)], Some(1000000)) == True
}

test grid_155_case() {
  verdict(1000000, [(#"6e616d6530", 1)], Some(1000001)) == True
}

test grid_156_case() {
  verdict(1000000, [(#"6e616d6530", 1)], Some(1000007)) == True
}

test grid_157_case() {
  verdict(1000000, [(#"6e616d6530", 2)], None) == False
}

test grid_158_case() {
  verdict(1000000, [(#"6e616d6530", 2)], Some(0)) == False
}

test grid_159_case() {
  verdict(1000000, [(#"6e616d6530", 2)], Some(1999999)) == False
}

test grid_160_case() {
  verdict(1000000, [(#"6e616d6530", 2)], Some(2000000)) == True
}

test grid_161_case() {
  verdict(1000000, [(#"6e616d6530", 2)], Some(2000001)) == True
}

test grid_162_case() {
  verdict(1000000, [(#"6e616d6530", 2)], Some(2000007)) == True
}

test grid_163_case() {
  verdict(1000000, [(#"6e616d6530", 3)], None) == False
}

test grid_164_case() {
  verdict(1000000, [(#"6e616d6530", 3)], Some(0)) == False
}

test grid_165_case() {
  verdict(1000000, [(#"6e616d6530", 3)], Some(2999999)) == False
}

test grid_166_case() {
  verdict(1000000, [(#"6e616d6530", 3)], Some(3000000)) == True
}

test grid_167_case() {
  verdict(1000000, [(#"6e616d6530", 3)], Some(3000001)) == True
}

test grid_168_case() {
  verdict(1000000, [(#"6e616d6530", 3)], Some(3000007)) == True
}

test grid_169_case() {
  verdict(1000000, [(#"6e616d6530", 10)], None) == False
}

test grid_170_case() {
  verdict(1000000, [(#"6e616d6530", 10)], Some(0)) == False
}

test grid_171_case() {
  verdict(1000000, [(#"6e616d6530", 10)], Some(9999999)) == False
}

test grid_172_case() {
  verdict(1000000, [(#"6e616d6530", 10)], Some(10000000)) == True
}

test grid_173_case() {
  verdict(1000000, [(#"6e616d6530", 10)], Some(10000001)) == True
}

test grid_174_case() {
  verdict(1000000, [(#"6e616d6530", 10)], Some(10000007)) == True
}

test grid_175_case() {
  verdict(1000000, [(#"6e616d6530", -1)], None) == True
}

test grid_176_case() {
  verdict(1000000, [(#"6e616d6530", -1)], Some(0)) == True
}

test grid_177_case() {
  verdict(1000000, [(#"6e616d6530", -1)], Some(1)) == True
}

test grid_178_case() {
  verdict(1000000, [(#"6e616d6530", -1)], Some(7)) == True
}

test grid_179_case() {
  verdict(1000000, [(#"6e616d6530", -3)], None) == True
}

test grid_180_case() {
  verdict(1000000, [(#"6e616d6530", -3)], Some(0)) == True
}

test grid_181_case() {
  verdict(1000000, [(#"6e616d6530", -3)], Some(1)) == True
}

test grid_182_case() {
  verdict(1000000, [(#"6e616d6530", -3)], Some(7)) == True
}

test grid_183_case() {
  verdict(1000000, [(#"6e616d6530", 1), (#"6e616d6531", 1)], None) == False
}

test grid_184_case() {
  verdict(1000000, [(#"6e616d6530", 1), (#"6e616d6531", 1)], Some(0)) == False
}

test grid_185_case() {
  verdict(1000000, [(#"6e616d6530", 1), (#"6e616d6531", 1)], Some(1999999)) == False
}

test grid_186_case() {
  verdict(1000000, [(#"6e616d6530", 1), (#"6e616d6531", 1)], Some(2000000)) == True
}

test grid_187_case() {
  verdict(1000000, [(#"6e616d6530", 1), (#"6e616d6531", 1)], Some(2000001)) == True
}

test grid_188_case() {
  verdict(1000000, [(#"6e616d6530", 1), (#"6e616d6531", 1)], Some(2000007)) == True
}

test grid_189_case() {
  verdict(1000000, [(#"6e616d6530", 1), (#"6e616d6531", 1), (#"6e616d6532", 1)], None) == False
}

test grid_190_case() {
  verdict(1000000, [(#"6e616d6530", 1), (#"6e616d6531", 1), (#"6e616d6532", 1)], Some(0)) == False
}

test grid_191_case() {
  verdict(1000000, [(#"6e616d6530", 1), (#"6e616d6531", 1), (#"6e616d6532", 1)], Some(2999999)) == False
}

test grid_192_case() {
  verdict(1000000, [(#"6e616d6530", 1), (#"6e616d6531", 1), (#"6e616d6532", 1)], Some(3000000)) == True
}

test grid_193_case() {
  verdict(1000000, [(#"6e616d6530", 1), (#"6e616d6531", 1), (#"6e616d6532", 1)], Some(3000001)) == True
}

test grid_194_case() {
  verdict(1000000, [(#"6e616d6530", 1), (#"6e616d6531", 1), (#"6e616d6532", 1)], Some(3000007)) == True
}

test grid_195_case() {
  verdict(1000000, [(#"6e616d6530", 2), (#"6e616d6531", 1)], None) == False
}

test grid_196_case() {
  verdict(1000000, [(#"6e616d6530", 2), (#"6e616d6531", 1)], Some(0)) == False
}

test grid_197_case() {
  verdict(1000000, [(#"6e616d6530", 2), (#"6e616d6531", 1)], Some(2999999)) == False
}

test grid_198_case() {
  verdict(1000000, [(#"6e616d6530", 2), (#"6e616d6531", 1)], Some(3000000)) == True
}

test grid_199_case() {
  verdict(1000000, [(#"6e616d6530", 2), (#"6e616d6531", 1)], Some(3000001)) == True
}

test grid_200_case() {
  verdict(1000000, [(#"6e616d6530", 2), (#"6e616d6531", 1)], Some(3000007)) == True
}

test grid_201_case() {
  verdict(1000000, [(#"6e616d6530", 1), (#"6e616d6531", -1)], None) == False
}

test grid_202_case() {
  verdict(1000000, [(#"6e616d6530", 1), (#"6e616d6531", -1)], Some(0)) == False
}

test grid_203_case() {
  verdict(1000000, [(#"6e616d6530", 1), (#"6e616d6531", -1)], Some(999999)) == False
}

test grid_204_case() {
  verdict(1000000, [(#"6e616d6530", 1), (#"6e616d6531", -1)], Some(1000000)) == True
}

test grid_205_case() {
  verdict(1000000, [(#"6e616d6530", 1), (#"6e616d6531", -1)], Some(1000001)) == True
}

test grid_206_case() {
  verdict(1000000, [(#"6e616d6530", 1), (#"6e616d6531", -1)], Some(1000007)) == True
}

test grid_207_case() {
  verdict(1000000, [(#"6e616d6530", 2), (#"6e616d6531", -3)], None) == False
}

test grid_208_case() {
  verdict(1000000, [(#"6e616d6530", 2), (#"6e616d6531", -3)], Some(0)) == False
}

test grid_209_case() {
  verdict(1000000, [(#"6e616d6530", 2), (#"6e616d6531", -3)], Some(1999999)) == False
}

test grid_210_case() {
  verdict(1000000, [(#"6e616d6530", 2), (#"6e616d6531", -3)], Some(2000000)) == True
}

test grid_211_case() {
  verdict(1000000, [(#"6e616d6530", 2), (#"6e616d6531", -3)], Some(2000001)) == True
}

test grid_212_case() {
  verdict(1000000, [(#"6e616d6530", 2), (#"6e616d6531", -3)], Some(2000007)) == True
}

test grid_213_case() {
  verdict(1000000, [(#"6e616d6530", 3), (#"6e616d6531", -2)], None) == False
}

test grid_214_case() {
  verdict(1000000, [(#"6e616d6530", 3), (#"6e616d6531", -2)], Some(0)) == False
}

test grid_215_case() {
  verdict(1000000, [(#"6e616d6530", 3), (#"6e616d6531", -2)], Some(2999999)) == False
}

test grid_216_case() {
  verdict(1000000, [(#"6e616d6530", 3), (#"6e616d6531", -2)], Some(3000000)) == True
}

test grid_217_case() {
  verdict(1000000, [(#"6e616d6530", 3), (#"6e616d6531", -2)], Some(3000001)) == True
}

test grid_218_case() {
  verdict(1000000, [(#"6e616d6530", 3), (#"6e616d6531", -2)], Some(3000007)) == True
}

test grid_219_case() {
  verdict(1000000, [(#"6e616d6530", -1), (#"6e616d6531", -1)], None) == True
}

test grid_220_case() {
  verdict(1000000, [(#"6e616d6530", -1), (#"6e616d6531", -1)], Some(0)) == True
}

test grid_221_case() {
  verdict(1000000, [(#"6e616d6530", -1), (#"6e616d6531", -1)], Some(1)) == True
}

test grid_222_case() {
  verdict(1000000, [(#"6e616d6530", -1), (#"6e616d6531", -1)], Some(7)) == True
}

test grid_223_case() {
  verdict(1000000, [(#"6e616d6530", 5), (#"6e616d6531", 1), (#"6e616d6532", -4)], None) == False
}

test grid_224_case() {
  verdict(1000000, [(#"6e616d6530", 5), (#"6e616d6531", 1), (#"6e616d6532", -4)], Some(0)) == False
}

test grid_225_case() {
  verdict(1000000, [(#"6e616d6530", 5), (#"6e616d6531", 1), (#"6e616d6532", -4)], Some(5999999)) == False
}

test grid_226_case() {
  verdict(1000000, [(#"6e616d6530", 5), (#"6e616d6531", 1), (#"6e616d6532", -4)], Some(6000000)) == True
}

test grid_227_case() {
  verdict(1000000, [(#"6e616d6530", 5), (#"6e616d6531", 1), (#"6e616d6532", -4)], Some(6000001)) == True
}

test grid_228_case() {
  verdict(1000000, [(#"6e616d6530", 5), (#"6e616d6531", 1), (#"6e616d6532", -4)], Some(6000007)) == True
}

test grid_229_case() {
  verdict(2500000, [(#"6e616d6530", 1)], None) == False
}

test grid_230_case() {
  verdict(2500000, [(#"6e616d6530", 1)], Some(0)) == False
}

test grid_231_case() {
  verdict(2500000, [(#"6e616d6530", 1)], Some(2499999)) == False
}

test grid_232_case() {
  verdict(2500000, [(#"6e616d6530", 1)], Some(2500000)) == True
}

test grid_233_case() {
  verdict(2500000, [(#"6e616d6530", 1)], Some(2500001)) == True
}

test grid_234_case() {
  verdict(2500000, [(#"6e616d6530", 1)], Some(2500007)) == True
}

test grid_235_case() {
  verdict(2500000, [(#"6e616d6530", 2)], None) == False
}

test grid_236_case() {
  verdict(2500000, [(#"6e616d6530", 2)], Some(0)) == False
}

test grid_237_case() {
  verdict(2500000, [(#"6e616d6530", 2)], Some(4999999)) == False
}

test grid_238_case() {
  verdict(2500000, [(#"6e616d6530", 2)], Some(5000000)) == True
}

test grid_239_case() {
  verdict(2500000, [(#"6e616d6530", 2)], Some(5000001)) == True
}

test grid_240_case() {
  verdict(2500000, [(#"6e616d6530", 2)], Some(5000007)) == True
}

test grid_241_case() {
  verdict(2500000, [(#"6e616d6530", 3)], None) == False
}

test grid_242_case() {
  verdict(2500000, [(#"6e616d6530", 3)], Some(0)) == False
}

test grid_243_case() {
  verdict(2500000, [(#"6e616d6530", 3)], Some(7499999)) == False
}

test grid_244_case() {
  verdict(2500000, [(#"6e616d6530", 3)], Some(7500000)) == True
}

test grid_245_case() {
  verdict(2500000, [(#"6e616d6530", 3)], Some(7500001)) == True
}

test grid_246_case() {
  verdict(2500000, [(#"6e616d6530", 3)], Some(7500007)) == True
}

test grid_247_case() {
  verdict(2500000, [(#"6e616d6530", 10)], None) == False
}

test grid_248_case() {
  verdict(2500000, [(#"6e616d6530", 10)], Some(0)) == False
}

test grid_249_case() {
  verdict(2500000, [(#"6e616d6530", 10)], Some(24999999)) == False
}

test grid_250_case() {
  verdict(2500000, [(#"6e616d6530", 10)], Some(25000000)) == True
}

test grid_251_case() {
  verdict(2500000, [(#"6e616d6530", 10)], Some(25000001)) == True
}

test grid_252_case() {
  verdict(2500000, [(#"6e616d6530", 10)], Some(25000007)) == True
}

test grid_253_case() {
  verdict(2500000, [(#"6e616d6530", -1)], None) == True
}

test grid_254_case() {
  verdict(2500000, [(#"6e616d6530", -1)], Some(0)) == True
}

test grid_255_case() {
  verdict(2500000, [(#"6e616d6530", -1)], Some(1)) == True
}

test grid_256_case() {
  verdict(2500000, [(#"6e616d6530", -1)], Some(7)) == True
}

test grid_257_case() {
  verdict(2500000, [(#"6e616d6530", -3)], None) == True
}

test grid_258_case() {
  verdict(2500000, [(#"6e616d6530", -3)], Some(0)) == True
}

test grid_259_case() {
  verdict(2500000, [(#"6e616d6530", -3)], Some(1)) == True
}

test grid_260_case() {
  verdict(2500000, [(#"6e616d6530", -3)], Some(7)) == True
}

test grid_261_case() {
  verdict(2500000, [(#"6e616d6530", 1), (#"6e616d6531", 1)], None) == False
}

test grid_262_case() {
  verdict(2500000, [(#"6e616d6530", 1), (#"6e616d6531", 1)], Some(0)) == False
}

test grid_263_case() {
  verdict(2500000, [(#"6e616d6530", 1), (#"6e616d6531", 1)], Some(4999999)) == False
}

test grid_264_case() {
  verdict(2500000, [(#"6e616d6530", 1), (#"6e616d6531", 1)], Some(5000000)) == True
}

test grid_265_case() {
  verdict(2500000, [(#"6e616d6530", 1), (#"6e616d6531", 1)], Some(5000001)) == True
}

test grid_266_case() {
  verdict(2500000, [(#"6e616d6530", 1), (#"6e616d6531", 1)], Some(5000007)) == True
}

test grid_267_case() {
  verdict(2500000, [(#"6e616d6530", 1), (#"6e616d6531", 1), (#"6e616d6532", 1)], None) == False
}

test grid_268_case() {
  verdict(2500000, [(#"6e616d6530", 1), (#"6e616d6531", 1), (#"6e616d6532", 1)], Some(0)) == False
}

test grid_269_case() {
  verdict(2500000, [(#"6e616d6530", 1), (#"6e616d6531", 1), (#"6e616d6532", 1)], Some(7499999)) == False
}

test grid_270_case() {
  verdict(2500000, [(#"6e616d6530", 1), (#"6e616d6531", 1), (#"6e616d6532", 1)], Some(7500000)) == True
}

test grid_271_case() {
  verdict(2500000, [(#"6e616d6530", 1), (#"6e616d6531", 1), (#"6e616d6532", 1)], Some(7500001)) == True
}

test grid_272_case() {
  verdict(2500000, [(#"6e616d6530", 1), (#"6e616d6531", 1), (#"6e616d6532", 1)], Some(7500007)) == True
}

test grid_273_case() {
  verdict(2500000, [(#"6e616d6530", 2), (#"6e616d6531", 1)], None) == False
}

test grid_274_case() {
  verdict(2500000, [(#"6e616d6530", 2), (#"6e616d6531", 1)], Some(0)) == False
}

test grid_275_case() {
  verdict(2500000, [(#"6e616d6530", 2), (#"6e616d6531", 1)], Some(7499999)) == False
}

test grid_276_case() {
  verdict(2500000, [(#"6e616d6530", 2), (#"6e616d6531", 1)], Some(7500000)) == True
}

test grid_277_case() {
  verdict(2500000, [(#"6e616d6530", 2), (#"6e616d6531", 1)], Some(7500001)) == True
}

test grid_278_case() {
  verdict(2500000, [(#"6e616d6530", 2), (#"6e616d6531", 1)], Some(7500007)) == True
}

test grid_279_case() {
  verdict(2500000, [(#"6e616d6530", 1), (#"6e616d6531", -1)], None) == False
}

test grid_280_case() {
  verdict(2500000, [(#"6e616d6530", 1), (#"6e616d6531", -1)], Some(0)) == False
}

test grid_281_case() {
  verdict(2500000, [(#"6e616d6530", 1), (#"6e616d6531", -1)], Some(2499999)) == False
}

test grid_282_case() {
  verdict(2500000, [(#"6e616d6530", 1), (#"6e616d6531", -1)], Some(2500000)) == True
}

test grid_283_case() {
  verdict(2500000, [(#"6e616d6530", 1), (#"6e616d6531", -1)], Some(2500001)) == True
}

test grid_284_case() {
  verdict(2500000, [(#"6e616d6530", 1), (#"6e616d6531", -1)], Some(2500007)) == True
}

test grid_285_case() {
  verdict(2500000, [(#"6e616d6530", 2), (#"6e616d6531", -3)], None) == False
}

test grid_286_case() {
  verdict(2500000, [(#"6e616d6530", 2), (#"6e616d6531", -3)], Some(0)) == False
}

test grid_287_case() {
  verdict(2500000, [(#"6e616d6530", 2), (#"6e616d6531", -3)], Some(4999999)) == False
}

test grid_288_case() {
  verdict(2500000, [(#"6e616d6530", 2), (#"6e616d6531", -3)], Some(5000000)) == True
}

test grid_289_case() {
  verdict(2500000, [(#"6e616d6530", 2), (#"6e616d6531", -3)], Some(5000001)) == True
}

test grid_290_case() {
  verdict(2500000, [(#"6e616d6530", 2), (#"6e616d6531", -3)], Some(5000007)) == True
}

test grid_291_case() {
  verdict(2500000, [(#"6e616d6530", 3), (#"6e616d6531", -2)], None) == False
}

test grid_292_case() {
  verdict(2500000, [(#"6e616d6530", 3), (#"6e616d6531", -2)], Some(0)) == False
}

test grid_293_case() {
  verdict(2500000, [(#"6e616d6530", 3), (#"6e616d6531", -2)], Some(7499999)) == False
}

test grid_294_case() {
  verdict(2500000, [(#"6e616d6530", 3), (#"6e616d6531", -2)], Some(7500000)) == True
}

test grid_295_case() {
  verdict(2500000, [(#"6e616d6530", 3), (#"6e616d6531", -2)], Some(7500001)) == True
}

test grid_296_case() {
  verdict(2500000, [(#"6e616d6530", 3), (#"6e616d6531", -2)], Some(7500007)) == True
}

test grid_297_case() {
  verdict(2500000, [(#"6e616d6530", -1), (#"6e616d6531", -1)], None) == True
}

test grid_298_case() {
  verdict(2500000, [(#"6e616d6530", -1), (#"6e616d6531", -1)], Some(0)) == True
}

test grid_299_case() {
  verdict(2500000, [(#"6e616d6530", -1), (#"6e616d6531", -1)], Some(1)) == True
}

test grid_300_case() {
  verdict(2500000, [(#"6e616d6530", -1), (#"6e616d6531", -1)], Some(7)) == True
}

test grid_301_case() {
  verdict(2500000, [(#"6e616d6530", 5), (#"6e616d6531", 1), (#"6e616d6532", -4)], None) == False
}

test grid_302_case() {
  verdict(2500000, [(#"6e616d6530", 5), (#"6e616d6531", 1), (#"6e616d6532", -4)], Some(0)) == False
}

test grid_303_case() {
  verdict(2500000, [(#"6e616d6530", 5), (#"6e616d6531", 1), (#"6e616d6532", -4)], Some(14999999)) == False
}

test grid_304_case() {
  verdict(2500000, [(#"6e616d6530", 5), (#"6e616d6531", 1), (#"6e616d6532", -4)], Some(15000000)) == True
}

test grid_305_case() {
  verdict(2500000, [(#"6e616d6530", 5), (#"6e616d6531", 1), (#"6e616d6532", -4)], Some(15000001)) == True
}

test grid_306_case() {
  verdict(2500000, [(#"6e616d6530", 5), (#"6e616d6531", 1), (#"6e616d6532", -4)], Some(15000007)) == True
}
