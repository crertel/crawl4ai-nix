{
  description = "Crawl4AI - Open-source LLM Friendly Web Crawler & Scraper";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    crawl4ai-src = {
      url = "github:unclecode/crawl4ai/v0.9.6";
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
          pp = python.pkgs;
          playwright-driver = pkgs.playwright-driver;
          nodejs = pkgs.nodejs;

          # nixpkgs' patchright is the GitHub source tree, which upstream says
          # is not the published package, and it is still 1.58.0. Crawl4AI
          # 0.9.6 requires patchright>=1.64.2. The PyPI wheel is the real
          # package. Its Chromium revision matches nixpkgs playwright-driver
          # 1.64.x (revision 1248), so PLAYWRIGHT_BROWSERS_PATH works.
          patchrightWheelInfo = {
            x86_64-linux = {
              url = "https://files.pythonhosted.org/packages/3f/66/7b5e5a2098dca0f10cfd5313c7bc6ecd95890661cdd1bd033a5186b2d42f/patchright-1.64.4-py3-none-manylinux1_x86_64.whl";
              hash = "sha256-pYCu4W6J7yVSxn6POIu68bfTG0tRIRodS1hDArn+tp8=";
            };
            aarch64-linux = {
              url = "https://files.pythonhosted.org/packages/31/3b/2f5a7fea04047389c063f1a2b2a77db0d53acd2cf1d339d7b74dd4718f4f/patchright-1.64.4-py3-none-manylinux_2_17_aarch64.manylinux2014_aarch64.whl";
              hash = "sha256-k9cZ3WopIbVTclYR1W1TruhffEbU1u/yILcbgXX/lTQ=";
            };
          };

          patchright = pp.buildPythonPackage rec {
            pname = "patchright";
            version = "1.64.4";
            format = "wheel";
            src = pkgs.fetchurl patchrightWheelInfo.${system};
            dependencies = [
              pp.greenlet
              pyee
            ];
            # The wheel bundles a Node.js binary. We override it at runtime
            # via PLAYWRIGHT_NODEJS_PATH and leave the bundled one as a fallback.
            nativeBuildInputs = [ pkgs.autoPatchelfHook ];
            buildInputs = [ pkgs.stdenv.cc.cc.lib ];
            pythonImportsCheck = [ "patchright" ];
            doCheck = false;
          };

          # This nixpkgs commit has not published these builds to cache.nixos.org.
          # Their test suites pull geopandas, datasets, matplotlib, and the OpenAI
          # cloud extras, none of which crawl4ai needs at runtime.
          scipy = pp.scipy.overridePythonAttrs (_: {
            doCheck = false;
          });
          alphashape = pp.alphashape.overridePythonAttrs (_: {
            doCheck = false;
            dependencies = [
              pp.click
              pp.click-log
              pp.shapely
              pp.numpy
              pp.trimesh
              pp.networkx
              pp.rtree
              scipy
            ];
          });
          joblib = pp.joblib.overridePythonAttrs (_: {
            doCheck = false;
          });
          nltk = pp.nltk.overridePythonAttrs (_: {
            doCheck = false;
            dependencies = [
              pp.click
              pp.defusedxml
              joblib
              pp.regex
              pp.tqdm
            ];
          });
          pyee = pp.pyee.overridePythonAttrs (_: {
            doCheck = false;
          });
          playwright = pp.playwright.overridePythonAttrs (_: {
            dependencies = [
              pp.greenlet
              pyee
            ];
          });
          playwright-stealth = pp.playwright-stealth.overridePythonAttrs (_: {
            dependencies = [ playwright ];
          });
          tokenizers = pp.tokenizers.overridePythonAttrs (_: {
            doCheck = false;
          });
          openai = pp.openai.overridePythonAttrs (_: {
            doCheck = false;
          });
          unclecode-litellm = pp.unclecode-litellm.overridePythonAttrs (_: {
            dependencies = [
              pp.aiohttp
              pp.click
              pp.fastuuid
              pp.httpx
              pp.importlib-metadata
              pp.jinja2
              pp.jsonschema
              openai
              pp.pydantic
              pp.python-dotenv
              pp.tiktoken
              tokenizers
            ];
          });

          crawl4ai = pp.buildPythonApplication {
            pname = "crawl4ai";
            version = "0.9.6";
            pyproject = true;
            src = crawl4ai-src;

            build-system = with pp; [
              setuptools
              wheel
            ];

            nativeBuildInputs = [
              pkgs.writableTmpDirAsHomeHook
            ];

            # nixpkgs is ahead of crawl4ai's compatible-release pins, and its
            # playwright Python package is 1.64.0 while crawl4ai asks for
            # >=1.64.1. The driver and browsers are 1.64.1.
            pythonRelaxDeps = [
              "aiosqlite"
              "beautifulsoup4"
              "playwright"
              "python-dotenv"
              "requests"
              "snowballstemmer"
              "xxhash"
            ];

            dependencies = [
              pp.aiofiles
              pp.aiohttp
              pp.aiosqlite
              alphashape
              pp.anyio
              pp.beautifulsoup4
              pp.brotli
              pp.chardet
              pp.click
              pp.cssselect
              pp.fake-useragent
              # httpx[http2]: AsyncUrlSeeder opens its client with http2=True.
              pp.h2
              pp.httpx
              pp.humanize
              pp.lark
              pp.lxml
              nltk
              pp.numpy
              pp.pillow
              playwright
              playwright-stealth
              pp.psutil
              pp.pydantic
              pp.pyopenssl
              pp.python-dotenv
              pp.pyyaml
              pp.rank-bm25
              pp.requests
              pp.rich
              pp.shapely
              pp.snowballstemmer
              unclecode-litellm
              pp.xxhash
              patchright
            ];

            # setup.py has side effects (creates ~/.crawl4ai) at module scope.
            # HOME is writable via writableTmpDirAsHomeHook. Skip the browser
            # download during build.
            env = {
              CRAWL4AI_MODE = "api";
              PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD = "1";
            };

            # Wrap executables so they find Playwright browsers and use Nix's
            # Node.js for the patchright driver.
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

            pythonImportsCheck = [ "crawl4ai" ];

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
