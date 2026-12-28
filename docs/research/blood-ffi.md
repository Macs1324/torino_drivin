# Binding Vulkan, SDL3 and native code from Blood

Source read: `anomalyco/blood` commit `e1eef3b9` (27 Dec 2026). **The flake pins release v0.0.25; line numbers
below are from the commit, so recheck a construct with `blood check` before relying on it.** Paths without a
prefix are in that repo. Tags: **[ran]** = I executed it, **[source]** = read in code or a test,
**[recall]** = from memory, unverified. I did not run the Blood compiler myself.

## 1. Decision

**Blood owns the game and the whole renderer design. One thin C file set (`native/`, prefix `ts_`) owns every
Vulkan and SDL call. Blood sends the C side a flat command stream once per frame.**

| Layer | Language | Holds |
|---|---|---|
| Simulation, streaming, culling, render graph, barrier planning, UI, audio DSP, mission logic | Blood | plain data, testable in the VM, model-checkable |
| Frame command stream (`[GpuCmd]` + side arrays + bytes) | Blood writes, C reads | the only hot ABI |
| Device, swapchain, pNext chains, allocator, pipelines, command replay, debug messenger, SDL window/input/audio device | C23 | small, mechanical, no policy |

Why not bind Vulkan directly in Blood, although it works (section 4)?

1. **Testing.** FFI cannot run in Blood's VM. A command stream is plain data, so barrier rules, resource lifetimes and
   frame pacing can be checked by `verify`, property tests and the deterministic scheduler without a GPU. This is
   the main reason: the direct form gives up Blood's best features exactly where renderer bugs live.
2. **pNext is awkward.** There is no public address-of (`@intrinsic` is std-only, `compiler/resolve/names.blood:132`), and C may not
   write a struct holding a `Ptr` through `mut` (`compiler/check/foreign_tests.blood:953`). In C it is ordinary code checked against the real headers.
3. **Precedent.** Every host in `pkg/ui` is C behind a narrow batched ABI, including 2,700 lines of real Vulkan in
   `pkg/ui/android/host/vulkan_android.c`. No package binds Vulkan from Blood; `pkg/gpu` is a pure contract with no Vulkan backend.
4. **Cost is not a reason either way.** Extern and `@indirect` calls are plain direct/indirect calls
   (`compiler/llvm/cfn_tests.blood:102`). A GPU-driven frame has hundreds of commands, not 100k.

Rules that follow:

- Prefer **C, not C++**. `.cpp` has no precedent and the link driver is `clang`, so the C++ runtime must be added by hand.
  VMA is C++; avoid it with a small block sub-allocator (a few 64-256 MB blocks, TLSF or buddy), planned in Blood if wanted.
- Do not depend on `pkg/ui`: on Linux it needs wgpu-native in `/usr/local`. Do reuse `pkg/math` (`perspective_rh_zo`, swap near/far for
  reverse-Z; packed `Vec3` is 12 B), `pkg/audio` (DSP, no device output), `pkg/image` (no KTX/BCn), `pkg/verify`, and `pkg/gpu`'s `LeaseTracker`/`FrameRing` ideas.
- Get Vulkan through `SDL_Vulkan_LoadLibrary` + `SDL_Vulkan_GetVkGetInstanceProcAddr`, with `VK_NO_PROTOTYPES`. Then the program links only SDL3,
  and a machine without Vulkan gets a message box instead of a loader error.

## 2. Package manifest

Shape proven by `examples/c-library/package.blood:4-7` and `pkg/ui/package.blood:20-57`.

```blood
Package {
    name: "native"
    ffi: Ffi {
        symbols: ["ts_*"]                       // add "@indirect" explicitly if used; "*" never matches it
        linux: Link {
            c_sources: ["c/ts_gpu.c", "c/ts_platform.c", "c/ts_audio.c"]
            include_dirs: ["c"]
            c_flags: ["-std=c23", "-fno-strict-aliasing", "-Wall"]
            libs: ["SDL3"]
        }
        windows: Link {
            lib_dirs: ["win/lib"]               // in-package: ts_native.lib (prebuilt, section 7), SDL3.lib
            libs: ["ts_native", "SDL3"]
            ld_flags: ["-Wl,/SUBSYSTEM:WINDOWS"]  // Blood adds /ENTRY:mainCRTStartup itself
        }
    }
}
```

Allowlist traps (`compiler/drive_core/workspace/manifest/parse.blood:585-655`):

- `c_flags` accept only `-I<package or system dir>`, `-std=`, `-O -D -U -W<word>`, `-g -w -fPIC -pthread` and a few `-f` flags.
  **Refused: `-mavx2`, `-isystem`, `-Xclang`.** C sources already get Blood's CPU level (x86-64-v3), so AVX2 needs no flag.
- `-I/-L/-rpath` outside the package only under `/usr/include`, `/usr/lib`, `/usr/local/...`, `/opt/homebrew/...`. **Nix store paths are refused**, and
  so is `$ORIGIN`. Nix paths must arrive through the compiler wrapper (section 6).
- Only a **local** package that declares `ffi` may hold `std.Unsafe` (`std/ffi/ptr.blood:15-21`).

## 3. The bridge ABI in Blood

```blood
namespace native

/// 64 bytes. Handles are table indices or u64, never Ptr, so the record stays flat.
@repr(C) @derive(Copy)
pub struct GpuCmd {
    op: u32            // OP_BEGIN_PASS, OP_BARRIERS, OP_DISPATCH, OP_DRAW_MESH_INDIRECT_COUNT, ...
    pipeline: u32
    push_at: u32       // offset into the frame's byte array
    push_len: u32
    a: u64
    b: u64
    c: u64
    d: u64
    x: u32
    y: u32
    z: u32
    w: u32
}

@repr(C) @derive(Copy)
pub struct InputEvent { kind: u32, device: u32, code: i32, value: f32, t_ns: u64 }

@repr(C) @derive(Copy)
pub struct FrameInfo { width: u32, height: u32, frame_slot: u32, flags: u32, gpu_ns: u64, present_ns: u64 }

pub shareable extern service Native {
    fn open(title: str, w: u32, h: u32, flags: u32) -> u64 = "ts_open"
    fn close(ctx: u64) = "ts_close"
    fn poll(ctx: u64, mut events: [InputEvent]) -> u64 = "ts_poll"
    fn begin_frame(ctx: u64, mut info: FrameInfo) -> i32 = "ts_begin_frame"
    fn submit(ctx: u64, cmds: [GpuCmd], bytes: [u8]) -> i32 = "ts_submit"
    fn upload(ctx: u64, dst_offset: u64, bytes: [u8]) = "ts_upload"
    fn upload_f32(ctx: u64, dst_offset: u64, xs: [f32]) = "ts_upload_f32"
    fn audio_write(ctx: u64, interleaved: [f32]) -> u64 = "ts_audio_write"
    fn screenshot(ctx: u64, mut rgba: [u8]) -> i32 = "ts_screenshot"
}
```

| Construct | Crosses as | Proof [source] |
|---|---|---|
| `xs: [T]`, `mut xs: [T]` | `(ptr, size_t)` | `examples/c-library/main.blood:5-8`; `pkg/ui/host/abi.blood` `poll(... mut ev: [HostEvent])` |
| `@ptr xs: [T]`, `@ptr mut`, `@ptr x: Option<[T]>` | flat pointer, `NULL` for `.None` | `pkg/jni/jni.blood:270-278` |
| `s: S` / `mut s: S` / `move s: S` | `const S*` / `S*` / by value | `compiler/check/foreign_tests.blood:245` |
| `str` | C string | `docs/guide/ffi.md`, foreign tests |
| `shareable extern service` | usable from worker jobs | `pkg/jni/jni.blood:254` |
| aggregates by value on Win64 | matches MSVC ABI | `tools/verify/windows-abi/dll/src/abi.blood` |

ABI rules to code by:

- Return `i32` for `VkResult`. A Blood enum result **traps** on an unknown tag (`compiler/llvm/ffi_callback_tests.blood:947`).
- Inside `@repr(C)` structs: no `Option`, no `CSize`/`CLong` behind a `Ptr` (use `u64`), fixed arrays `[T; N]` are fine, unions exist (`@repr(C, union)`, `foreign_tests.blood:2701`).
- `mut` and written `@ptr` arguments are `noalias` against other pointers in the call (`foreign_tests.blood:223`). Never pass overlapping slices.
- A buffer is freed after its **last use in Blood**, even if C kept the address. C must copy, or Blood must hold it: `defer keep(v)` with `priv fn keep<T>(_v: T) {}`.
- Put `_Static_assert(sizeof(GpuCmd) == 64)` in C. `@derive(abi.C)` can generate the C declaration (`pkg/ui/host/abi.blood` uses it), which removes drift.

## 4. Direct Vulkan calls (escape hatch, proven form)

Use only for an experiment or a call that does not fit the stream.

```blood
// needs symbols: ["ts_*", "@indirect"]
priv shareable extern service VkCall {
    // First parameter must be the u64 function pointer. No varargs.
    @indirect fn dispatch(fp: u64, cmd: u64, x: u32, y: u32, z: u32)
    @indirect fn barrier2(fp: u64, cmd: u64, dep: DependencyInfo)
    @indirect fn features2(fp: u64, gpu: u64, mut f: Features2)
}

fn go(fp: u64, cmd: u64) {
    provide { std.Unsafe } { provide { VkCall } { VkCall.dispatch(fp, cmd, 8, 8, 1) } }
}
```

Proof: `examples/c-host/words.blood:5-7,53-58` with `examples/c-host/package.blood:3`; the closest model is the JNI vtable in
`pkg/jni/jni.blood:254-291`; `dlsym` to `@indirect` in `std/sys/darwin_tls_roots.blood:36-50`. An `@export` cannot `needs` an `@indirect` service
(`compiler/check/sig_node_tests.blood:566`).

### pNext chains from Blood

`p_next` must be `u64`, not `Ptr`, or the struct cannot be a `mut` output:

```blood
@repr(C) @derive(Copy)
struct Features2 { s_type: u32, pad: u32, p_next: u64, features: [u32; 55] }   // 240 bytes
```

The linked struct needs an address that stays put. Take it from C memory and write through `MutPtr` (`std/ffi/ptr.blood:51,65`):

```blood
// Native.scratch(n) = "ts_scratch": returns memory valid until the next frame
let at = Native.scratch(std.mem.size_of<Vulkan13Features>())
provide { std.Unsafe } { std.ffi.MutPtr.from_raw<Vulkan13Features>(at).write(v13) }
let f2 = Features2 { s_type: 1000059000, pad: 0, p_next: at, features: [0; 55] }
```

Sizes measured with Vulkan-Headers 1.4.363 on x86-64 **[ran]**: DeviceCreateInfo 72, Features2 240 (features at 16), Vulkan13Features 80, MemoryBarrier2 48,
ImageMemoryBarrier2 96, DependencyInfo 64, RenderingInfo 72, RenderingAttachmentInfo 72, BufferCopy2 40, PushConstantRange 12, SDL_Event 128.

## 5. Mapped memory, callbacks, threads

**Mapped memory.** Blood cannot turn a raw address into a `[T]`. Three ways, best first:

1. `Native.upload*(offset, slice)`: C does a bounds check and `memcpy` into the persistently mapped ring. Build data in a cached `Vec`, then copy.
   That is also the correct access pattern for write-combined / ReBAR memory. Jobs write disjoint ranges in parallel, since the service is `shareable`.
2. `MutPtr.write_at` for a few values.
3. For large in-place generation, C calls a Blood `@c_fn` with `(ptr, len)`, received as `mut dst: [T]`. Never read from that slice.

**Callbacks.** A C function pointer to Blood code comes from `@c_fn` + `@c_symbol` (`tools/verify/windows-abi/dll/src/abi.blood:66-93`):

```blood
@c_fn("ts_cb_log")
pub fn on_log(level: i32, text: [u8]) { ... }

extern service Callbacks {
    @c_symbol("ts_cb_log") fn log_fn() -> std.ffi.CFn<fn(i32, [u8])>;
}
```

- Synchronous callbacks can pass a named function plus a `mut` context directly (`examples/c-library/main.blood:7,22`). Stored closures cannot capture.
- State for asynchronous callbacks: `std.hot.box_new_shared<T>(...) -> u64` as the context, `try_with_box_mut` inside (`std/hot.blood:198,596`). It returns `.None` when another thread holds it.
- Foreign threads may enter Blood (`ffi_callback_tests.blood:996`), **but a trap in a callback ends the process**.

**Decision: no foreign thread enters Blood.** The SDL audio callback and the Vulkan debug messenger live in C and touch only lock-free rings. Blood mixes audio in 5-10 ms blocks on
its own job and pushes with `audio_write`; C outputs silence on underrun and counts it. SDL video/events stay on the main thread.

## 6. NixOS toolchain

Put SDL3 in `buildInputs`; `vulkan-headers` too, **not in `packages`** (today it is in `packages`, whose include path is not meant for the target; move it). The mkShell hooks then set
`NIX_CFLAGS_COMPILE` and `NIX_LDFLAGS`, which the Nix clang wrapper turns into include, `-L` and rpath flags.

Verified **[ran]** with clang 21.1.8, lld 21.1.8, SDL3 3.4.20: `clang -march=x86-64-v3 t.c -fuse-ld=lld -lSDL3 -lm` builds, runs, and has RUNPATH to the SDL3 store path. Details that matter:

- The wrapper ignores those variables unless `NIX_CC_WRAPPER_TARGET_HOST_x86_64_unknown_linux_gnu=1` (mkShell sets it; a bare environment fails with `'SDL3/SDL.h' file not found`).
- **Blood strips `CPATH`, `C_INCLUDE_PATH` and similar** (`compiler/drive_core/toolchain/link_toolchain.blood:491-503`). Do not use them. `NIX_*`, `LIBRARY_PATH`, `LIB` and `INCLUDE` survive.
- Blood may skip clang and call `ld.lld` with arguments read from `clang -###` (`direct_ld.blood`). That output does contain the Nix `-L` and `-rpath` **[ran]**. If a link loses a library, set `BLOOD_DIRECT_LD=0`.
- `BLOOD_CC` must point to a file named exactly `clang` or `<triple>-clang`, with no `.sh` (`docs/targets.md:42`). Clang 16 to 23 is accepted.
- Shipping: a Nix-built ELF has store paths for the loader and rpath. For a Linux release, link against an old glibc sysroot through the wrapper, or run `patchelf --set-interpreter /lib64/ld-linux-x86-64.so.2 --set-rpath '$ORIGIN/lib'`, and bundle `libSDL3.so.0`.

One wrapper serves both targets. It is required for Windows: the stock Nix wrapper adds `-fPIC`, and a parallel run of the real compiler already failed with
`clang: error: unsupported option '-fPIC' for target 'x86_64-pc-windows-msvc'`.

```sh
#!/bin/sh
# must be named "clang"
win=0
for a in "$@"; do case "$a" in --target=*windows*) win=1 ;; esac; done
if [ "$win" = 1 ]; then
  export LIB="$TS_WIN_LIB"
  exec @clang_unwrapped@/bin/clang "$@"
fi
exec @clang_wrapped@/bin/clang "$@"
```

`nix/blood.nix` uses `--set-default BLOOD_CC`, so the devshell can export `BLOOD_CC=<wrapper>/bin/clang`. `lld-link` comes from the same `lld` package on `PATH`.

## 7. Windows from Linux

Target: `x86_64-pc-windows-msvc` only, marked experimental (`docs/targets.md`).

### What Blood asks the linker for

`compiler/drive_core/link_policy.blood` (`WINDOWS_SYSTEM_LIBS`, `link_platform_args`): `kernel32 synchronization bcrypt ws2_32 legacy_stdio_definitions msvcrt ucrt vcruntime`, found through `LIB`.

With Microsoft's files that means: from the **Windows SDK** `um/x64` (kernel32, synchronization, bcrypt, ws2_32) and `ucrt/x64` (ucrt); from the **MSVC CRT** `lib/x64`
(msvcrt, vcruntime, legacy_stdio_definitions, oldnames). If C sources go through Blood, also headers `crt/include`, `sdk/include/{ucrt,um,shared}` in `INCLUDE`.
`xwin` (nixpkgs 0.10.0) fetches them, and Blood knows its layout (`compiler/emit/native_probe_tests.blood:3562`), **but it requires accepting Microsoft's licence. That is the user's choice, so do not do it.**

### Decision: no Microsoft files at all

This works end to end **[ran]**. I took the Windows LLVM IR that Blood had emitted for a hello program, compiled it with unwrapped clang, and linked it with Blood's exact flags against the set
below. The 175 KB `hello.exe` printed `ciao torino`, exit 0, under Wine 11.0. A second program linked the C bridge form with SDL3 3.4.22 and ran `SDL_Init` (dummy video driver).

| File in `LIB` | Source |
|---|---|
| `kernel32 synchronization bcrypt ws2_32 ucrt` `.lib` | copy of `lib<name>.a` from nixpkgs `pkgsCross.ucrt64.windows.mingw_w64` (14.0.0, 7 MB) |
| `vcruntime.lib` | copy of `libvcruntime140.a`, same package |
| `legacy_stdio_definitions.lib`, `oldnames.lib` | empty archives made with `lld-link /lib` |
| `msvcrt.lib` | our own `crt.c` below |
| `SDL3.lib`, `SDL3.dll` | official `SDL3-devel-3.4.22-VC.zip`, `lib/x64` |

**C sources:** mingw headers do **not** compile for the msvc target (`stdlib.h:274: expected ';' after top level declarator`). So for Windows compile `native/c/*.c` separately with
`clang --target=x86_64-w64-windows-gnu`, archive to `ts_native.lib`, and link that as an in-package library (section 2). By-value structs, stdio and SDL calls worked across the two objects **[ran]**.
Do not use `long` (32-bit), `long double` or `__thread` in the bridge.

`crt.c`, the whole CRT replacement (start-up, TLS directory, stack probe, float marker), as tested:

```c
__asm__(".section .drectve,\"yn\"\n.ascii \" /INCLUDE:_tls_used\"\n.text\n");
typedef unsigned long long u64; typedef unsigned int u32;
int _fltused = 0x9875; u32 _tls_index = 0;
#pragma section(".tls", long, read, write)
#pragma section(".tls$ZZZ", long, read, write)
#pragma section(".CRT$XLA", long, read)
#pragma section(".CRT$XLZ", long, read)
#pragma section(".rdata$T", long, read)
__declspec(allocate(".tls")) char _tls_start = 0;
__declspec(allocate(".tls$ZZZ")) char _tls_end = 0;
__declspec(allocate(".CRT$XLA")) const u64 __xl_a = 0;
__declspec(allocate(".CRT$XLZ")) const u64 __xl_z = 0;
typedef struct { const void *s, *e, *i, *c; u32 z, f; } TlsDir;
__declspec(allocate(".rdata$T")) const TlsDir _tls_used =
    { &_tls_start, &_tls_end, &_tls_index, (const u64 *)&__xl_a + 1, 0, 0 };
__asm__(".globl __chkstk\n__chkstk:\n push %rcx\n push %rax\n cmp $0x1000,%rax\n lea 24(%rsp),%rcx\n jb 2f\n"
        "1: sub $0x1000,%rcx\n testq %rcx,(%rcx)\n sub $0x1000,%rax\n cmp $0x1000,%rax\n ja 1b\n"
        "2: sub %rax,%rcx\n testq %rcx,(%rcx)\n pop %rax\n pop %rcx\n ret\n");
extern int main(int, char **, char **);
int _configure_narrow_argv(int); int _initialize_narrow_environment(void);
int *__p___argc(void); char ***__p___argv(void); char **_get_initial_narrow_environment(void);
__declspec(noreturn) void exit(int);
void mainCRTStartup(void) {
    _configure_narrow_argv(1); _initialize_narrow_environment();
    exit(main(*__p___argc(), *__p___argv(), _get_initial_narrow_environment()));
}
```

Limits: no C++ static constructors, no SEH `__try` in C, no `/DELAYLOAD` (needs `delayimp.lib`), no `/GS` cookies. None is needed here.

**Not yet proven:** `blood build --target x86_64-pc-windows-msvc` driving this itself through the wrapper, threads (`PoolTasks`) and a Vulkan window on real Windows. Fallback if the direct build fails: `--emit ir`, then compile and link as above; that route is proven.
Wine (`wine64Packages.minimal`, 39 MB download) is a good headless smoke test but says nothing about GPU performance.

## 8. SIMD, layout, jobs

- Default CPU is x86-64-v3 (AVX2). Keep it for releases; `BLOOD_CPU=znver3` only for local profiling (`docs/guide/perf.md:39`).
- `simd<f32, 8>` with `std.simd.f32x8.{load_slice, store_slice, splat, fma, select, reduce_add}`; `+ - * /` and comparisons are lane-wise operators, masks via `std.simd.boolx8.bitmask` (`std/simd.blood:1-19`; real use `pkg/audio/core/fft.blood:83-119`). There is no gather, and ordinary structs have no operator overloading, so vector maths reads as calls. Write hot kernels on `simd` values.
- SoA: `@derive(std.SoA)` gives `T.SoA` with one `Vec` per field and `view_of` slices (`std/soa.blood:1-18`, use in `std/soa_tests.blood:27-60`). Use it for instances, particles, traffic and lights. `@align(128)` or `std.sync.CachePadded` for per-worker counters.
- Hot integer loops: `@overflow(wrap)`. Release keeps overflow and bounds checks. Take slices once and loop over `0..xs.len()` so checks can fold.
- `Vec.get` and enum `match` copy payloads. Use indexing and small `Copy` structs with `u32` indices, not enums with large payloads.

```blood
fn cull(planes: Planes, b: Bounds, mut visible: [u8]) needs { std.tasks.Tasks } {
    std.tasks.par_for_chunks_mut(mut visible, 1024, |chunk: u64, mut out: [u8]| -> () {
        cull_range(planes, b, chunk * 1024, mut out)      // f32x8 kernel
    })
}
// at the root: provide { std.tasks.PoolTasks } { run_game() }
```

Signature: `std/tasks.blood:2893`; call form: `std/tasks_tests.blood:863`. Other tools: `par_map_dynamic` (:2966), `for_n_bounded` (:3328), `Channel`, `Mutex`, `Atomic`.

Frame job plan: fork-join bursts only (`par_for_chunks_mut`) inside the frame; 6 to 10 chunks per worker, each at least 20-50 us (**[recall]** as a sizing rule). Each parallel call allocates scope state and forks, so batch phases: about 8-12 parallel regions per frame, not hundreds.
Keep long IO and decompression in a separate bounded scope (max 3-4), because **a blocking C call holds its pool slot** (`docs/guide/concurrency.md:20`); fence waits belong on the main thread only. Set `BLOOD_THREADS` to physical cores minus one or two and measure.

Release build: `--lto thin --opt 3`, later `--pgo generate/use`. Profile with `blood profile --lines` and `--alloc`; put `@budget(max_heap_allocs: 0)` on tests of per-frame code.

## 9. Compiler limits to design around

| Limit | Value [source] | Consequence |
|---|---|---|
| Items in a constant sequence | 1,048,576 (`compiler/bir/types.blood:51`) | load city data and SPIR-V from files, never embed |
| Stack frame | 16 MiB (`compiler/codegen/layout.blood:253`) | main stack is 8 MiB; keep big arrays in `Vec` |
| Parser nesting | 128 (`compiler/syntax/parse.blood:9`) | flatten generated code |
| Type nesting | 64; C struct nesting 16 | no issue if structs stay flat |
| One emitted object | 64 MiB (`compiler/emit/cc_digest.blood:722`) | split generated tables |
| VM test steps | 50 M (`compiler/runner/test_exec.blood:1706`) | small models; run physics tests natively |
| Foreign parameters | 255 | none |

Language gaps that cost effort: no `dyn`, no capturing stored closures (use tagged data plus `match`), no operator overloading, no `as`, no imports (full paths), traps end the process and skip `defer`, no compatibility promise between releases.

Mitigations: pin the release (done); save games atomically and often because a trap is fatal; install a C crash logger that prints the last command stream; keep packages small for fast rechecks; use hot reload (`--emit dylib --state-type`) only after the base is stable.

## 10. Order of work

1. Move `vulkan-headers` to `buildInputs`, add the dual wrapper, build a triangle through `submit`.
2. Add `--script`, `--screenshot` and `--profile-json` paths on the bridge (input injection happens in Blood by appending `InputEvent`s, so it needs no C).
3. Build the Windows `LIB` folder as a flake derivation; run hello and the bridge under Wine on every milestone, so Windows never rots.
4. Write the `verify` model for frame slots, swapchain recreation and buffer leases against the command stream before adding async compute.

## 11. Downloads and licences

| Item | Verified | Licence |
|---|---|---|
| SDL3 3.4.22 VC devel zip, 16,959,273 bytes, sha256 `8e2abf2c6a0d91593b1cc9af6da5368f916da7fc8defae1bb1921247ba30954b`, from github.com/libsdl-org/SDL | downloaded, linked, run under Wine | zlib: "Permission is granted to anyone to use this software for any purpose, including commercial applications, and to alter it and redistribute it freely"; credit "would be appreciated but is not required" |
| mingw-w64 14.0.0 import libraries and headers (nixpkgs) | fetched, linked | runtime licence (fetched COPYING): redistribution allowed in source and binary; binaries "must reproduce the accompanying copyright notice". Include `COPYING.MinGW-w64-runtime.txt` in the Windows build |
| Vulkan-Headers 1.4.363 (nixpkgs) | compiled against | Apache-2.0 or MIT **[recall]**; build-time only |

My experiment files are in `/tmp/claude-1000/s/421153787305/scratchpad/ffi-exp` (temporary).
