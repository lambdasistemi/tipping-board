{ CHaP, pkgs, ... }:
let
  fix-libs =
    { lib, pkgs, ... }:
    {
      packages.cardano-crypto-praos.components.library.pkgconfig = lib.mkForce [ [ pkgs.libsodium-vrf ] ];
      packages.cardano-crypto-class.components.library.pkgconfig = lib.mkForce [
        [
          pkgs.libsodium-vrf
          pkgs.secp256k1
          pkgs.libblst
        ]
      ];
    };
  licenseFile =
    { pkgs, ... }:
    let
      license = pkgs.writeText "LICENSE" "Apache-2.0\n";
    in
    {
      packages.singular-ledger-provider.components.library.postUnpack = "cp ${license} $sourceRoot/../LICENSE";
      packages.koios-ledger-provider.components.library.postUnpack = "cp ${license} $sourceRoot/../LICENSE";
    };
  project = pkgs.haskell-nix.cabalProject' (
    { pkgs, ... }:
    {
      name = "tip-board";
      src = pkgs.lib.cleanSource ./..;
      cabalProjectFileName = "cabal.project";
      compiler-nix-name = "ghc9123";
      modules = [
        fix-libs
        licenseFile
      ];
      inputMap = {
        "https://chap.intersectmbo.org/" = CHaP;
      };
      shell = {
        tools = {
          cabal = { };
          fourmolu = { };
          hlint = { };
        };
        exactDeps = true;
        additional =
          ps: with ps; [
            singular-registry
            singular-ledger-provider
            koios-ledger-provider
            cardano-wallet-tools
            cardano-wallet-tools.components.sublibs.ledger
            cardano-wallet-tools.components.sublibs.wallet
            opt-env-conf
            hspec
            QuickCheck
            file-embed
          ];
        withHoogle = false;
        buildInputs = [
          pkgs.pkg-config
          pkgs.lmdb
          pkgs.liburing
        ];
      };
    }
  );
in
{
  inherit project;
  shell = project.shell;
}
