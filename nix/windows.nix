# Cross-builds Blood programs into Windows x86-64 .exe files without any Microsoft files.
#
# Blood emits COFF objects for x86_64-pc-windows-msvc. They are linked here against mingw-w64's
# startup code and UCRT import libraries, stored under the .lib names Blood asks for.
# C sources are compiled for x86_64-w64-windows-gnu (same C ABI) because the mingw-w64 headers
# do not support clang's MSVC mode.
#
# pkgs: nixpkgs for x86_64-linux; blood: ./blood.nix; llvm: pkgs.llvmPackages_21
{
  pkgs,
  blood,
  llvm,
}: let
  inherit (pkgs) lib;
  mingw = pkgs.pkgsCross.mingw-ucrt-x86_64;
  crt = mingw.windows.mingw_w64;
  headers = mingw.windows.mingw_w64_headers;
  gcc = mingw.stdenv.cc.cc; # only for libgcc.a (128-bit integer helpers)
  clang = lib.getExe' llvm.clang-unwrapped "clang";
  resourceDir = "${llvm.clang-unwrapped.lib}/lib/clang/${lib.versions.major llvm.clang-unwrapped.version}";

  sdl3 = pkgs.stdenvNoCC.mkDerivation (finalAttrs: {
    pname = "sdl3-mingw-bin";
    version = "3.4.20";
    src = pkgs.fetchurl {
      url = "https://github.com/libsdl-org/SDL/releases/download/release-${finalAttrs.version}/SDL3-devel-${finalAttrs.version}-mingw.tar.gz";
      hash = "sha256-0tO/P7l6kLIukIowbXNiYx7xurIp2Yj+ZmlZXcKc2e0=";
    };
    dontConfigure = true;
    dontBuild = true;
    dontFixup = true;
    installPhase = ''
      mkdir -p $out/lib
      cp -r x86_64-w64-mingw32/bin x86_64-w64-mingw32/include $out/
      cp x86_64-w64-mingw32/lib/libSDL3.dll.a $out/lib/SDL3.lib
      cp LICENSE.txt $out/
    '';
    meta.license = lib.licenses.zlib;
  });

  # Names clang's MSVC target expects from vcruntime.
  shim = pkgs.writeText "blood-win-shim.S" ''
    .text
    .globl __chkstk
    __chkstk: # rax = bytes to probe; every register is kept
      pushq %rcx
      pushq %rax
      cmpq $0x1000, %rax
      leaq 24(%rsp), %rcx
      jb 2f
    1:
      subq $0x1000, %rcx
      testq %rcx, (%rcx)
      subq $0x1000, %rax
      cmpq $0x1000, %rax
      ja 1b
    2:
      subq %rax, %rcx
      testq %rcx, (%rcx)
      popq %rax
      popq %rcx
      ret
    .data
    .globl _fltused
    _fltused:
      .long 0x9875
  '';

  libs = pkgs.runCommand "blood-windows-libs" {nativeBuildInputs = [llvm.llvm];} ''
    mkdir -p $out/lib
    cd $out/lib
    for a in ${crt}/lib/lib*.a; do
      n=''${a##*/lib}
      ln -s "$a" "''${n%.a}.lib"
    done
    rm -f msvcrt.lib vcruntime.lib legacy_stdio_definitions.lib

    libgcc=$(echo ${gcc}/lib/gcc/x86_64-w64-mingw32/*/libgcc.a)
    llvm-ar -M <<MRI
    CREATE msvcrt.lib
    ADDMOD ${crt}/lib/crt2.o
    ADDLIB ${crt}/lib/libmingw32.a
    ADDLIB ${crt}/lib/libmingwex.a
    ADDLIB $libgcc
    SAVE
    END
    MRI

    ${clang} --target=x86_64-w64-windows-gnu -c ${shim} -o $TMPDIR/shim.o
    llvm-ar rcs vcruntime.lib $TMPDIR/shim.o
    # Asked for by name, but everything in them is already covered above.
    llvm-ar rcs legacy_stdio_definitions.lib
    llvm-ar rcs liblibcmt.a
    llvm-ar rcs liboldnames.a

    ln -s ${sdl3}/lib/SDL3.lib SDL3.lib
    # The system library is vulkan-1.dll; packages may ask for either name.
    llvm-dlltool -m i386:x86-64 -d ${pkgs.vulkan-loader.src}/loader/vulkan-1.def \
      -D vulkan-1.dll -l vulkan-1.lib
    ln -s vulkan-1.lib vulkan.lib
  '';

  cc = pkgs.writeShellScriptBin "clang" ''
    set -f
    is_c=0 is_link=0
    for a in "$@"; do
      case "$a" in
        *.c) is_c=1 ;;
        -Wl,/MANIFEST:NO) is_link=1 ;;
      esac
    done
    if [ $is_link = 1 ]; then
      exec ${clang} "$@" -Wl,/lldmingw -Wl,/LIBPATH:${libs}/lib
    fi
    if [ $is_c = 1 ]; then
      args=()
      for a in "$@"; do
        case "$a" in
          --target=x86_64-pc-windows-msvc) args+=(--target=x86_64-w64-windows-gnu) ;;
          -fms-runtime-lib=*) ;;
          *) args+=("$a") ;;
        esac
      done
      exec ${clang} -nostdlibinc -resource-dir ${resourceDir} \
        -isystem ${sdl3}/include -isystem ${pkgs.vulkan-headers}/include \
        -isystem ${headers}/include "''${args[@]}"
    fi
    exec ${clang} "$@"
  '';

  # Same command line as `blood`, preset for Windows builds.
  bloodWindows = pkgs.writeShellScriptBin "blood-windows" ''
    export BLOOD_CC=${cc}/bin/clang
    export PATH=${lib.makeBinPath [llvm.lld]}:$PATH
    cmd=$1
    shift
    exec ${lib.getExe blood} "$cmd" --target windows-x64 "$@"
  '';
in {
  inherit bloodWindows cc libs sdl3;
}
