{
  description = "The tip board: a Lean model, a simulator built from it, and the documentation";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/7f4e8517083e42a1b38907598dadc02c7235b30e";
    docs.url = "github:paolino/dev-assets/a9d7371c1118de4026ba6ee3a9c3b54614924b82?dir=mkdocs";
  };

  outputs =
    { self, nixpkgs, docs }:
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
      app = name: script:
        pkgs.writeShellApplication {
          inherit name;
          runtimeInputs = leanTools;
          text = "exec bash ${script} \"$@\"";
        };
      leanCheck = app "lean-check" "scripts/check-lean.sh";
      simulatorCheck = app "simulator-check" "scripts/check-simulator.sh";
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
        default = pkgs.mkShell { packages = leanTools; };
        docs = docsShell;
      };
      packages.${system} = {
        lean-check = leanCheck;
        simulator-check = simulatorCheck;
      };
      apps.${system} = {
        lean-check = { type = "app"; program = pkgs.lib.getExe leanCheck; };
        simulator-check = { type = "app"; program = pkgs.lib.getExe simulatorCheck; };
      };
      checks.${system} = {
        lean = sandboxed "lean" leanCheck;
        simulator = sandboxed "simulator" simulatorCheck;
      };
    };
}
