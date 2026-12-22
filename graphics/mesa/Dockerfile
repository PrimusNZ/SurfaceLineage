# Build environment for SurfaceLineage's Android Mesa (NDK cross build). Host tools only;
# the NDK is mounted from the kernel tree's prebuilts at /ndk.
# LLVM/clang/SPIR-V/libclc build the host mesa_clc and vtn_bindgen2, which the Intel drivers
# (crocus, hasvk, iris, anv) need to precompile their internal OpenCL C shaders.
FROM debian:trixie
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      meson ninja-build bison flex pkg-config python3 python3-mako python3-yaml python3-packaging \
      python3-ply glslang-tools git ca-certificates xz-utils file gcc g++ libc6-dev \
      llvm-19-dev libclang-19-dev libclang-cpp19-dev libllvmspirvlib-19-dev libclc-19-dev libclc-19 \
      spirv-tools zlib1g-dev libzstd-dev libexpat1-dev libdrm-dev \
    && rm -rf /var/lib/apt/lists/*
