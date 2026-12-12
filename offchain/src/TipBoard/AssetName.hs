module TipBoard.AssetName (tipAssetName) where

import Cardano.Crypto.Hash.Blake2b (Blake2b_256)
import Cardano.Crypto.Hash.Class (hashToBytes, hashWith)
import Cardano.Ledger.Mary.Value (AssetName (..))
import Data.ByteString.Short qualified as Short
import Data.Text (Text)
import Data.Text.Encoding (encodeUtf8)

tipAssetName :: Text -> AssetName
tipAssetName identifier =
    AssetName
        ( Short.toShort
            (hashToBytes (hashWith @Blake2b_256 encodeUtf8 identifier))
        )
