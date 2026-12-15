{- |
Module      : TipBoard.Identity
Description : The release and the commit a tip board was built from
License     : Apache-2.0

@--version@ and the overview of the program state the release of the
tip board, the commit it was built from, and the release and commit of
the wallet library it embeds.

The Haskell build never knows its commit, which the commit must not
invalidate: the executable carries a fixed-width slot, and the Nix
packaging overwrites the slot's payload in a copy of the built
executable. A build nobody stamped, such as a bare @cabal build@, reads
@unknown@.
-}
module TipBoard.Identity
    ( boardVersion
    , releaseVersion
    , builtCommit
    , commitFromSlot
    , commitSlot
    ) where

import Cardano.Wallet.Tools.Wallet (walletVersion)
import Data.Version
    ( Version (..)
    , makeVersion
    , showVersion
    , versionBranch
    )
import Paths_tip_board qualified as Paths

{- | The version the program states: the release, then the commit of
the board and the version of the wallet library as tags.
-}
boardVersion :: Version
boardVersion =
    Version
        (versionBranch releaseVersion)
        [ "commit-" <> builtCommit
        , "wallet-" <> showVersion walletVersion
        ]

-- | The release of this package: its first three version components.
releaseVersion :: Version
releaseVersion = makeVersion (take 3 (versionBranch Paths.version))

{- | The slot the Nix packaging stamps: a fixed marker, then a payload of
64 bytes, @unknown@ padded with @#@ until stamped.
-}
commitSlot :: String
commitSlot =
    "TIP-BOARD-COMMIT-SLOT-V1:unknown#########################################################"
{-# NOINLINE commitSlot #-}

-- | The commit a slot states, or @unknown@ when its payload is empty.
commitFromSlot :: String -> String
commitFromSlot slot =
    case takeWhile (/= '#') (drop (length marker) slot) of
        "" -> "unknown"
        commit -> commit
  where
    marker :: String
    marker = "TIP-BOARD-COMMIT-SLOT-V1:"

-- | The commit stamped into this executable, or @unknown@.
builtCommit :: String
builtCommit = commitFromSlot commitSlot
