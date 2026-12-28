{
  description = "Torino driving simulator: Blood + custom Vulkan renderer";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/c555305170f8bdcc9d420912c04cdf3d6d61d08c";

  outputs = {
    self,
    nixpkgs,
  }: let
    system = "x86_64-linux";
    pkgs = nixpkgs.legacyPackages.${system};
    llvm = pkgs.llvmPackages_21;
    blood = pkgs.callPackage ./nix/blood.nix {inherit (llvm) clang lld;};
    windows = import ./nix/windows.nix {inherit pkgs blood llvm;};
    runtimeLibs = with pkgs; [sdl3 vulkan-loader meshoptimizer];

    # Blood refuses a cache inside the checkout, so give it a folder of its own.
    bloodCache = ''
      export BLOOD_CACHE_DIR="''${XDG_CACHE_HOME:-$HOME/.cache}/torinosimulator/blood"
      export BLOOD_CACHE_MAX_GB=8
      mkdir -p "$BLOOD_CACHE_DIR"
    '';
  in {
    packages.${system} = {
      inherit blood;
      blood-windows = windows.bloodWindows;
      sdl3-windows = windows.sdl3;
    };

    devShells.${system} = {
      default = pkgs.mkShell {
        packages =
          [
            blood
            llvm.clang
            llvm.lld
          ]
          ++ (with pkgs; [
            # renderer
            vulkan-tools
            util-linux # flock
            vulkan-validation-layers
            shader-slang
            glslang
            spirv-tools
            # asset pipeline and inspection
            (python3.withPackages (p: with p; [numpy pillow pyproj shapely fonttools]))
            jq
            just
            imagemagick
            ktx-tools
            gdal
            assimp
            ffmpeg-headless
          ]);
        buildInputs = runtimeLibs ++ [pkgs.vulkan-headers];

        shellHook =
          bloodCache
          + ''
            export NIX_LDFLAGS="$NIX_LDFLAGS -rpath ${pkgs.lib.makeLibraryPath runtimeLibs}"
            # Not the host's: a desktop's own PipeWire or Mesa there does not fit these libraries (libjack: undefined symbol).
            export LD_LIBRARY_PATH="${pkgs.lib.makeLibraryPath runtimeLibs}"
            export TORINO_DEVSHELL=1
            export VK_LAYER_PATH="${pkgs.vulkan-validation-layers}/share/vulkan/explicit_layer.d"
          '';
      };

      # Cross-build and smoke-test the Windows .exe. Uses no Microsoft files.
      windows = pkgs.mkShell {
        packages = [windows.bloodWindows pkgs.wineWow64Packages.stable];
        shellHook =
          bloodCache
          + ''
            export SDL3_WINDOWS="${windows.sdl3}/bin"
            export LD_LIBRARY_PATH="${pkgs.lib.makeLibraryPath [pkgs.vulkan-loader]}"
            export WINEDEBUG=-all WINEDLLOVERRIDES="mscoree,mshtml="
          '';
      };
    };
  };
}
