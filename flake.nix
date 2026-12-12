{
  description = "rainy75-zmk-macos: devShell and lint checks (shellcheck, py_compile, nixfmt)";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-26.05-darwin";

    flake-parts = {
      url = "github:hercules-ci/flake-parts";
      inputs.nixpkgs-lib.follows = "nixpkgs";
    };

    treefmt-nix = {
      url = "github:numtide/treefmt-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    inputs@{ flake-parts, ... }:
    flake-parts.lib.mkFlake { inherit inputs; } {
      systems = [
        "aarch64-darwin"
        "x86_64-linux"
      ];

      imports = [ inputs.treefmt-nix.flakeModule ];

      perSystem =
        {
          config,
          lib,
          pkgs,
          ...
        }:
        let
          inherit (lib) fileset;

          python = pkgs.python3;

          devShell = pkgs.mkShellNoCC {
            packages = [
              pkgs.shellcheck
              python
              config.treefmt.build.wrapper
            ];
          };

          # Each check sees only the files it reads, so a change elsewhere (README.md, docs/,
          # keymap/, .github/, upstream.lock) keeps every check's derivation path and the CI
          # reuses the cached result.
          mkSource =
            files:
            fileset.toSource {
              root = ./.;
              fileset = fileset.unions files;
            };

          shellFiles = fileset.fileFilter (f: f.hasExt "sh") ./.;
          pythonFiles = fileset.fileFilter (f: f.hasExt "py") ./.;

          mkCheck =
            {
              name,
              src,
              nativeBuildInputs,
              script,
            }:
            pkgs.stdenvNoCC.mkDerivation {
              pname = "rainy75-zmk-macos-${name}";
              version = "0";
              inherit src nativeBuildInputs;
              dontConfigure = true;
              buildPhase = ''
                runHook preBuild
                ${script}
                runHook postBuild
              '';
              installPhase = ''
                runHook preInstall
                touch "$out"
                runHook postInstall
              '';
              dontFixup = true;
            };
        in
        {
          devShells.default = devShell;

          # Only nixfmt: shfmt and ruff format would rewrite most of the compact shell and
          # Python style, so they are left out.
          treefmt = {
            flakeCheck = false; # replaced by checks.fmt, which only sees the formatted files
            projectRootFile = "flake.nix";
            programs.nixfmt.enable = true;
          };

          checks = {
            inherit devShell;

            # nixfmt --check
            fmt = config.treefmt.build.check (mkSource [ (fileset.fileFilter (f: f.hasExt "nix") ./.) ]);

            # Same as the old lint.yml (ludeeus/action-shellcheck, severity: warning)
            shellcheck = mkCheck {
              name = "shellcheck";
              src = mkSource [ shellFiles ];
              nativeBuildInputs = [ pkgs.shellcheck ];
              script = ''
                find . -type f -name '*.sh' -print0 | sort -z | xargs -0 shellcheck --severity=warning
              '';
            };

            # python -m py_compile on every Python file (today: scripts/ota_flasher_macos.py)
            py-compile = mkCheck {
              name = "py-compile";
              src = mkSource [ pythonFiles ];
              nativeBuildInputs = [ python ];
              script = ''
                find . -type f -name '*.py' -print0 | sort -z | xargs -0 python3 -m py_compile
              '';
            };
          };
        };
    };
}
