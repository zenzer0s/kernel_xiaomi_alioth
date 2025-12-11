#!/usr/bin/env bash
#
# Android Kernel Build Script (Clean build for alioth only, clang only)
# Simplified local version — no Telegram, auto clean out/

set -euo pipefail
IFS=$'\n\t'

# === CONFIG ===
KERNEL_DIR="$(pwd)"
DEVICE="alioth"
MODEL="Poco F3"
VERSION="Stable"

# Output files
OUT_DIR="out"
IMAGE="${KERNEL_DIR}/${OUT_DIR}/arch/arm64/boot/Image"
DTBO="${KERNEL_DIR}/${OUT_DIR}/arch/arm64/boot/dtbo.img"
DTS_SOURCE="arch/arm64/boot/dts/vendor/qcom"

# Build info
VERBOSE=0
KERVER=$(make kernelversion)
COMMIT_HEAD=$(git log --oneline -1)
DATE=$(date)
STAMP=$(TZ=Asia/Kolkata date +"%Y%m%d-%H%M%S")

# === ZIP NAME LOGIC (Updated for GitHub Actions) ===
if [ -z "${ZIP_NAME:-}" ]; then
  # Default name if running locally or no custom name provided
  FINAL_ZIP="FD-${DEVICE}-KERNEL-AOSP-${STAMP}.zip"
else
  # Use custom name from GitHub Actions input
  FINAL_ZIP="${ZIP_NAME}-${STAMP}.zip"
fi

# Compiler selection
COMPILER="aosp"

# === Toolchain Setup ===
cloneTC() {
  if [ "$COMPILER" = "aosp" ]; then
    if [ ! -d clangB ]; then
      mkdir clangB && cd clangB
      CLANG_VERSION="clang-r547379"
      wget -q "https://android.googlesource.com/platform/prebuilts/clang/host/linux-x86/+archive/refs/heads/master/${CLANG_VERSION}.tgz"
      tar -xf "${CLANG_VERSION}.tgz"
      cd ..
      git clone --depth=1 https://github.com/LineageOS/android_prebuilts_gcc_linux-x86_aarch64_aarch64-linux-android-4.9.git gcc
      git clone --depth=1 https://github.com/LineageOS/android_prebuilts_gcc_linux-x86_arm_arm-linux-androideabi-4.9.git gcc32
    fi
    PATH="${KERNEL_DIR}/clangB/bin:${KERNEL_DIR}/gcc/bin:${KERNEL_DIR}/gcc32/bin:$PATH"
  else
    echo "Compiler not defined"; exit 1
  fi
}

exports() {
  if [ -d "${KERNEL_DIR}/clangB" ]; then
    export KBUILD_COMPILER_STRING="$(${KERNEL_DIR}/clangB/bin/clang --version | head -n1)"
  fi

  export ARCH=arm64
  export SUBARCH=arm64
  export KBUILD_BUILD_HOST="server"
  export KBUILD_BUILD_USER="zen"
  export PROCS=$(nproc --all)
  export DISTRO=$(source /etc/os-release && echo "${NAME}")
  export CI_BRANCH="${CI_BRANCH:-staging}"

  # Force clang for everything
  export CC=clang
  export HOSTCC=clang
  export HOSTCXX=clang++
}

clean_build() {
  echo ""
  echo "🧹 Cleaning old build output..."
  rm -rf "${OUT_DIR}"
  mkdir -p "${OUT_DIR}"
  echo "✅ Cleaned out/ directory"
  echo ""
}

compile() {
  START=$(date +%s)

  echo ""
  echo "=============================================="
  echo "🚀 Starting kernel build for $MODEL ($DEVICE)"
  echo "Date: $DATE"
  echo "Compiler: $COMPILER"
  echo "Compiler String: $KBUILD_COMPILER_STRING"
  echo "Commit: $COMMIT_HEAD"
  echo "=============================================="
  echo ""

  set +e
  make O=out CC=clang ARCH=arm64 vendor/alioth_defconfig
  make -j"$PROCS" O=out \
    ARCH=arm64 \
    LLVM=1 \
    LLVM_IAS=1 \
    CROSS_COMPILE=aarch64-linux-gnu- \
    CROSS_COMPILE_COMPAT=arm-linux-gnueabi- \
    V=$VERBOSE 2>&1 | tee error.log
  BUILD_STATUS=$?
  set -e

  if [ $BUILD_STATUS -ne 0 ] || [ ! -f "$IMAGE" ]; then
    echo "❌ Build failed for $MODEL ($DEVICE)"
    echo "Check error.log for details."
    exit 1
  fi

  find "${OUT_DIR}/${DTS_SOURCE}" -name '*.dtb' -exec cat {} + >"${OUT_DIR}/arch/arm64/boot/dtb"
  DTB="${KERNEL_DIR}/out/arch/arm64/boot/dtb"

  END=$(date +%s)
  DIFF=$((END - START))
  echo ""
  echo "✅ Build completed in $((DIFF/60))m $((DIFF%60))s for $MODEL ($DEVICE)"
  echo ""
}

zipping() {
  [ -d AnyKernel3 ] || git clone https://github.com/zen0s-aospforge/Anykernel3.git -b main AnyKernel3

  cp "$IMAGE" "$DTBO" "$DTB" AnyKernel3/
  cd AnyKernel3
  zip -r9 "../${FINAL_ZIP}" *
  cd ..

  MD5CHECK=$(md5sum "$FINAL_ZIP" | cut -d' ' -f1)
  echo ""
  echo "=============================================="
  echo "✅ Kernel zip created: ${FINAL_ZIP}"
  echo "📁 Location: ${KERNEL_DIR}/${FINAL_ZIP}"
  echo "🔑 MD5: $MD5CHECK"
  echo "=============================================="
}

# === Run Steps ===
cloneTC
exports
clean_build
compile
zipping