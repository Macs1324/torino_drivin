# Blood toolchain, pinned to one upstream release and kept inside this flake.
{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
  makeWrapper,
  clang,
  lld,
}:
stdenv.mkDerivation (finalAttrs: {
  pname = "blood";
  version = "0.0.25";

  src = fetchurl {
    url = "https://github.com/anomalyco/blood/releases/download/v${finalAttrs.version}/blood-${finalAttrs.version}-linux-x86_64.tar.gz";
    # From the release's SHA256SUMS.txt.
    sha256 = "0c5e90877eda2a174500dbe02f37b35b0c5e771a7e60919b3eb42cb517fd7e84";
  };
  sourceRoot = ".";

  nativeBuildInputs = [autoPatchelfHook makeWrapper];
  buildInputs = [stdenv.cc.cc.lib];
  dontConfigure = true;
  dontBuild = true;
  dontStrip = true;

  installPhase = ''
    runHook preInstall
    mkdir -p $out/libexec/blood $out/bin
    cp -a blood blood-dev std-store $out/libexec/blood/
    if [ -d share ]; then cp -a share $out/libexec/blood/; fi
    for b in blood blood-dev; do
      makeWrapper $out/libexec/blood/$b $out/bin/$b \
        --set-default BLOOD_TOOLCHAIN local \
        --set-default BLOOD_TOOLCHAIN_AUTO 0 \
        --set-default BLOOD_CC ${clang}/bin/clang \
        --prefix PATH : ${lib.makeBinPath [clang lld]}
    done
    runHook postInstall
  '';

  meta = {
    description = "Blood programming language toolchain";
    homepage = "https://github.com/anomalyco/blood";
    license = lib.licenses.mit;
    platforms = ["x86_64-linux"];
    mainProgram = "blood";
  };
})
