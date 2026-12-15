{
  description = "The tip board: a Lean model, a simulator built from it, and the documentation";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/7f4e8517083e42a1b38907598dadc02c7235b30e";
    docs.url = "github:paolino/dev-assets/a9d7371c1118de4026ba6ee3a9c3b54614924b82?dir=mkdocs";
    hackageNix = {
      url = "github:input-output-hk/hackage.nix/3b3bc29ed7432aac7c1f8aa5472afc8fd340e0e8";
      flake = false;
    };
    haskellNix = {
      url = "github:input-output-hk/haskell.nix/04f3b8ad4063be341cb773e79c3ff3d88f2cb6d7";
      inputs.hackage.follows = "hackageNix";
    };
    iohkNix = {
      url = "github:input-output-hk/iohk-nix/0ce7cc21b9a4cfde41871ef486d01a8fafbf9627";
      inputs.nixpkgs.follows = "haskellNix/nixpkgs-unstable";
    };
    CHaP = {
      url = "github:intersectmbo/cardano-haskell-packages/8479db771a3186eb326e42d8480eddc20a208275";
      flake = false;
    };
    singular.url = "github:lambdasistemi/singular/6193aa6537b46020e7b2c192c559d6c6566b15fa?dir=offchain";
  };

  nixConfig = {
    extra-substituters = [ "https://cache.iog.io" ];
    extra-trusted-public-keys = [ "hydra.iohk.io:f/Ea+s+dFdN+3Y/G+FDgSq+a5NEWhJGzdjvKNGv0/EQ=" ];
  };

  outputs =
    { self, nixpkgs, docs, haskellNix, iohkNix, CHaP, singular, ... }:
    let
      system = "x86_64-linux";
      pkgs = import nixpkgs { inherit system; };
      docsPkgs = docs.inputs.nixpkgs.legacyPackages.${system};
      terminalTheme = docsPkgs.python3Packages.buildPythonPackage {
        pname = "mkdocs-terminal";
        version = "4.8.0";
        format = "wheel";
        src = docsPkgs.fetchurl {
          url = "https://files.pythonhosted.org/packages/cd/21/7eb37356eeeaa87be873c806ea84794b3b81285e49a6c7c4a250c66729a6/mkdocs_terminal-4.8.0-py3-none-any.whl";
          sha256 = "86af80cc7152aa61e9058db0a84eefae56e769222e81eb5291ad87e89d3f2922";
        };
        dependencies = with docsPkgs.python3Packages; [
          jinja2
          markdown
          mkdocs
          pygments
          pymdown-extensions
        ];
      };
      docsShell = docs.devShells.${system}.default.overrideAttrs (old: {
        buildInputs = (old.buildInputs or [ ]) ++ [ terminalTheme ];
      });
      leanTools = [
        pkgs.lean4
        pkgs.gcc
        pkgs.nodejs
        pkgs.coreutils
        pkgs.findutils
        pkgs.gnugrep
        pkgs.gnused
        pkgs.gawk
        pkgs.diffutils
        pkgs.bash
        pkgs.git
      ];
      aikenStandardLibrary = pkgs.fetchFromGitHub {
        owner = "aiken-lang";
        repo = "stdlib";
        rev = "v2.2.0";
        hash = "sha256-BDaM+JdswlPasHsI03rLl4OR7u5HsbAd3/VFaoiDTh4=";
      };
      aikenFuzz = pkgs.fetchFromGitHub {
        owner = "aiken-lang";
        repo = "fuzz";
        rev = "v2";
        hash = "sha256-aUsH/aRlU0GgOXAzMej2TPa/OBSMy5PiF7Vo/S/a+jU=";
      };
      policyDependencies = pkgs.runCommand "policy-dependencies" { } ''
        mkdir -p $out
        cp -r ${aikenStandardLibrary} $out/aiken-lang-stdlib
        cp -r ${aikenFuzz} $out/aiken-lang-fuzz
        cat > $out/packages.toml <<'EOF'
        [[packages]]
        name = "aiken-lang/stdlib"
        version = "v2.2.0"
        requirements = []
        source = "github"

        [[packages]]
        name = "aiken-lang/fuzz"
        version = "v2"
        requirements = []
        source = "github"
        EOF
      '';
      app = name: script:
        pkgs.writeShellApplication {
          inherit name;
          runtimeInputs = leanTools;
          text = "exec bash ${script} \"$@\"";
        };
      leanCheck = app "lean-check" "scripts/check-lean.sh";
      simulatorCheck = app "simulator-check" "scripts/check-simulator.sh";
      policyCheck = pkgs.writeShellApplication {
        name = "policy-check";
        runtimeInputs = leanTools ++ [
          pkgs.aiken
          pkgs.util-linux
        ];
        text = "exec bash scripts/check-policy.sh ${policyDependencies} \"$@\"";
      };
      haskellPkgs = import haskellNix.inputs.nixpkgs-unstable {
        inherit system;
        overlays = [
          iohkNix.overlays.crypto
          haskellNix.overlay
          iohkNix.overlays.haskell-nix-crypto
        ];
      };
      tipBoardProject = import ./offchain/nix/project.nix {
        inherit CHaP;
        pkgs = haskellPkgs;
      };
      tipBoardComponents = tipBoardProject.project.hsPkgs.tip-board.components;
      # the cwt of the wallet library pin the board mounts, the oracle of the mount
      cwtOfPin = tipBoardProject.project.hsPkgs.cardano-wallet-tools.components.exes.cwt;
      # the release the manifest states and the commit the flake stands at
      boardCommit = self.rev or self.dirtyRev or "unknown";
      # the commit of the wallet library the board pins, read from the pin itself
      walletCommit =
        builtins.head (
          builtins.match
            ".*location: https://github.com/lambdasistemi/cardano-wallet-tools[[:space:]]+tag: ([0-9a-f]{40}).*"
            (builtins.readFile ./offchain/cabal.project)
        );
      stamp = import ./nix/stamp-commit.nix { pkgs = haskellPkgs; };
      # the program as it is packaged: the commits of the board and of the wallet
      # library stamped into it; the build the tests run is the unstamped one
      tipBoardStamped = stamp {
        exe = tipBoardComponents.exes.tip-board;
        program = "tip-board";
        stamps = [
          { slot = "TIP-BOARD-COMMIT-SLOT-V1"; commit = boardCommit; }
          { slot = "CWT-COMMIT-SLOT-V1"; commit = walletCommit; }
        ];
      };
      offchainCheck = pkgs.writeShellApplication {
        name = "offchain-check";
        runtimeInputs = [
          pkgs.nix
          pkgs.nodejs
          pkgs.coreutils
          pkgs.diffutils
          pkgs.findutils
          pkgs.gnugrep
          pkgs.git
        ];
        text = ''
          cmp onchain/plutus.json offchain/data/plutus.json
          node scripts/check-singular-pin.mjs
          node scripts/check-singular-pin.mjs --selftest
          nix develop .#offchain --quiet -c bash scripts/check-format-lint.sh
          echo "the formatter and the linter accept the sources"
          TIP_BOARD=${tipBoardComponents.exes.tip-board}/bin/tip-board \
            CWT=${cwtOfPin}/bin/cwt \
            ${tipBoardComponents.tests.unit-tests}/bin/unit-tests
          node scripts/check-version.mjs --selftest
          node scripts/check-version.mjs \
            ${tipBoardStamped}/bin/tip-board \
            ${cwtOfPin}/bin/cwt \
            ${boardCommit}
          node scripts/check-linked.mjs ${tipBoardStamped}/bin/tip-board
          node scripts/check-reader-mutants.mjs
        '';
      };
      journeyCheck = pkgs.writeShellApplication {
        name = "journey-check";
        runtimeInputs = leanTools ++ [ pkgs.nodejs ];
        text = ''
          node scripts/journey.mjs --selftest
          node scripts/hunter.mjs --selftest
          node scripts/check-hunter-mutants.mjs
          node scripts/check-run-script.mjs
          scratch=$(mktemp -d /tmp/jc.XXXXXX)
          trap 'rm -rf "$scratch"' EXIT
          (cd lean && lake build tip-board-driver >&2 && lake exe tip-board-driver ../offchain/journey/scenarios) > "$scratch/journey-corpus.json"
          export JOURNEY_CORPUS="$scratch/journey-corpus.json"
          export JOURNEY_TMP="$scratch"
          export TIP_BOARD=${tipBoardComponents.exes.tip-board}/bin/tip-board
          export TIP_BOARD_FIXTURE=${tipBoardComponents.exes.tip-board-fixture}/bin/tip-board-fixture
          export SINGULAR=${singular.packages.${system}.singular}/bin/singular
          export DEVNET=${singular.packages.${system}.devnet}/bin/devnet
          node scripts/journey.mjs
        '';
      };
      sandboxed = name: program:
        pkgs.runCommand name { } ''
          cp -r ${self} work
          chmod -R u+w work
          cd work
          export HOME=$TMPDIR
          ${pkgs.lib.getExe program}
          touch $out
        '';
    in
    {
      devShells.${system} = {
        default = pkgs.mkShell { packages = leanTools ++ [ pkgs.aiken pkgs.util-linux ]; };
        docs = docsShell;
        offchain = tipBoardProject.shell;
      };
      packages.${system} = {
        lean-check = leanCheck;
        simulator-check = simulatorCheck;
        policy-check = policyCheck;
        offchain-check = offchainCheck;
        journey-check = journeyCheck;
        tip-board = tipBoardStamped;
        tip-board-fixture = tipBoardComponents.exes.tip-board-fixture;
        tip-board-unit-tests = tipBoardComponents.tests.unit-tests;
        devnet = singular.packages.${system}.devnet;
        singular = singular.packages.${system}.singular;
      };
      apps.${system} = {
        lean-check = { type = "app"; program = pkgs.lib.getExe leanCheck; };
        simulator-check = { type = "app"; program = pkgs.lib.getExe simulatorCheck; };
        policy-check = { type = "app"; program = pkgs.lib.getExe policyCheck; };
        offchain-check = { type = "app"; program = pkgs.lib.getExe offchainCheck; };
        journey-check = { type = "app"; program = pkgs.lib.getExe journeyCheck; };
      };
      checks.${system} = {
        lean = sandboxed "lean" leanCheck;
        simulator = sandboxed "simulator" simulatorCheck;
        policy = sandboxed "policy" policyCheck;
      };
    };
}
