{
  description = "Crawl4AI - Open-source LLM Friendly Web Crawler & Scraper";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    crawl4ai-src = {
      url = "github:unclecode/crawl4ai/v0.8.6";
      flake = false;
    };
  };

  outputs =
    { self, nixpkgs, crawl4ai-src }:
    let
      supportedSystems = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      forAllSystems = nixpkgs.lib.genAttrs supportedSystems;
    in
    {
      packages = forAllSystems (
        system:
        let
          pkgs = import nixpkgs { inherit system; };

          python = pkgs.python312;
          playwright-driver = pkgs.playwright-driver;
          nodejs = pkgs.nodejs;

          # Platform-specific patchright wheel URLs and hashes
          patchrightWheelInfo = {
            x86_64-linux = {
              url = "https://files.pythonhosted.org/packages/py3/p/patchright/patchright-1.58.2-py3-none-manylinux1_x86_64.whl";
              hash = "sha256-E670FsWfI/D7VSZYKBiQ7zSdsr7i5EnBWVYIZ8Lmy2E=";
            };
            aarch64-linux = {
              url = "https://files.pythonhosted.org/packages/py3/p/patchright/patchright-1.58.2-py3-none-manylinux_2_17_aarch64.manylinux2014_aarch64.whl";
              hash = "sha256-DmjQxTi1vSvW7wsTJ+nnZsORnVrq3ot71LKezTrfwLQ=";
            };
          };

          # Python package overlay for packages not in nixpkgs
          pythonOverlay = final: prev: {

            # Patchright - Playwright fork for undetected browser automation.
            # Wheel-only package; bundles a Node.js binary and JS driver.
            # We replace the bundled node with Nix's nodejs at runtime via
            # PLAYWRIGHT_NODEJS_PATH.
            patchright = final.buildPythonPackage rec {
              pname = "patchright";
              version = "1.58.2";
              format = "wheel";
              src = pkgs.fetchurl patchrightWheelInfo.${system};
              dependencies = with final; [
                greenlet
                pyee
              ];
              # The wheel bundles a ~121MB Node.js binary. We don't need to
              # autopatch it because we override the path at runtime via
              # PLAYWRIGHT_NODEJS_PATH, but we leave it in place as a fallback.
              nativeBuildInputs = [ pkgs.autoPatchelfHook ];
              buildInputs = [ pkgs.stdenv.cc.cc.lib ];
              pythonImportsCheck = [ "patchright" ];
              doCheck = false;
            };

            # Playwright stealth - anti-bot-detection patches for Playwright
            playwright-stealth = final.buildPythonPackage rec {
              pname = "playwright-stealth";
              version = "2.0.2";
              src = pkgs.fetchurl {
                url = "https://files.pythonhosted.org/packages/61/ee/871901103c7b2a12070011fd4d978191f8f962837bf8bb51847274f528fa/playwright_stealth-2.0.2.tar.gz";
                hash = "sha256-rFflGHMZDaXmU+A3IOlIyPCj0GsJjx1WdjED0j7kgUM=";
              };
              pyproject = true;
              build-system = with final; [ poetry-core ];
              dependencies = with final; [ playwright ];
              doCheck = false;
            };

            # Unclecode's LiteLLM fork
            unclecode-litellm = final.buildPythonPackage rec {
              pname = "unclecode-litellm";
              version = "1.81.13";
              src = pkgs.fetchurl {
                url = "https://files.pythonhosted.org/packages/source/u/unclecode_litellm/unclecode_litellm-1.81.13.tar.gz";
                hash = "sha256-23DjTj6FnAoH8CywLqpkT4+ktOzF4vO+mli9fRw/7tw=";
              };
              pyproject = true;
              build-system = with final; [ setuptools wheel ];
              dependencies = with final; [
                fastuuid
                httpx
                openai
                python-dotenv
                tiktoken
                importlib-metadata
                tokenizers
                click
                jinja2
                aiohttp
                pydantic
                jsonschema
              ];
              doCheck = false;
              pythonImportsCheck = [ ]; # Skip import check - litellm has complex init
            };

            # Alphashape - computational geometry
            alphashape = final.buildPythonPackage rec {
              pname = "alphashape";
              version = "1.3.1";
              src = pkgs.fetchurl {
                url = "https://files.pythonhosted.org/packages/source/a/alphashape/alphashape-1.3.1.tar.gz";
                hash = "sha256-eic0CvxfjtMBV3rOxGuwzyutpUEARfcokULnNe9pd+w=";
              };
              format = "setuptools";
              dependencies = with final; [
                click
                click-log
                shapely
                numpy
                trimesh
                networkx
                rtree
                scipy
              ];
              doCheck = false;
            };
          };

          # Python with our overlay applied
          customPython = python.override {
            packageOverrides = pythonOverlay;
          };

          pp = customPython.pkgs;

          crawl4ai = pp.buildPythonApplication {
            pname = "crawl4ai";
            version = "0.8.6";
            pyproject = true;
            src = crawl4ai-src;

            build-system = with pp; [
              setuptools
              wheel
            ];

            nativeBuildInputs = [
              pkgs.writableTmpDirAsHomeHook
            ];

            # nixpkgs has newer lxml (6.x) and snowballstemmer (3.x) than
            # crawl4ai's ~= constraints allow; they're API-compatible.
            pythonRelaxDeps = [
              "lxml"
              "snowballstemmer"
            ];

            dependencies = with pp; [
              aiofiles
              aiohttp
              aiosqlite
              anyio
              lxml
              pp.unclecode-litellm
              numpy
              pillow
              playwright
              pp.patchright
              python-dotenv
              requests
              beautifulsoup4
              pp.playwright-stealth
              xxhash
              rank-bm25
              snowballstemmer
              pydantic
              pyopenssl
              psutil
              pyyaml
              nltk
              rich
              cssselect
              httpx
              fake-useragent
              click
              chardet
              brotli
              humanize
              lark
              pp.alphashape
              shapely
            ];

            # setup.py has side effects (creates ~/.crawl4ai) at module scope.
            # We need HOME to be writable (handled by writableTmpDirAsHomeHook)
            # and we skip the browser download during build.
            env = {
              CRAWL4AI_MODE = "api"; # Skip playwright browser install during build
              PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD = "1";
            };

            # Wrap all executables so they can find Playwright browsers
            # and use Nix's Node.js for the patchright driver.
            makeWrapperArgs = [
              "--set"
              "PLAYWRIGHT_BROWSERS_PATH"
              "${playwright-driver.browsers}"
              "--set"
              "PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD"
              "1"
              "--set"
              "PLAYWRIGHT_NODEJS_PATH"
              "${pkgs.lib.getExe nodejs}"
            ];

            doCheck = false;

            meta = {
              description = "Open-source LLM Friendly Web Crawler & Scraper";
              homepage = "https://github.com/unclecode/crawl4ai";
              license = pkgs.lib.licenses.asl20;
              mainProgram = "crwl";
            };
          };
        in
        {
          default = crawl4ai;
          crawl4ai = crawl4ai;
        }
      );

      # Dev shell for working on crawl4ai itself
      devShells = forAllSystems (
        system:
        let
          pkgs = import nixpkgs { inherit system; };
        in
        {
          default = pkgs.mkShell {
            packages = [
              self.packages.${system}.default
              pkgs.playwright-driver.browsers
            ];

            shellHook = ''
              export PLAYWRIGHT_BROWSERS_PATH="${pkgs.playwright-driver.browsers}"
              export PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD=1
              export PLAYWRIGHT_NODEJS_PATH="${pkgs.lib.getExe pkgs.nodejs}"
            '';
          };
        }
      );
    };
}
