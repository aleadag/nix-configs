{
  fetchFromGitHub,
  lib,
  python3,
}:

python3.pkgs.buildPythonApplication rec {
  pname = "breathe-cli";
  version = "1.14.0";

  src = fetchFromGitHub {
    owner = "marekkowalczyk";
    repo = "breathe-cli";
    rev = "v${version}";
    hash = "sha256-kxbR5FLB7zdHm7TzYt9NEP0aZxcAVPH2JOKfYEAQtZs=";
  };

  pyproject = true;
  build-system = [ python3.pkgs.setuptools ];

  # Upstream is a single-file app: py-modules = ["breathe"], breathe = "breathe:main".
  pythonImportsCheck = [ "breathe" ];

  meta = {
    description = "Paced resonance breathing trainer for HFrEF vagal training";
    homepage = "https://github.com/marekkowalczyk/breathe-cli";
    license = lib.licenses.mit;
    mainProgram = "breathe";
    platforms = lib.platforms.unix;
  };
}
