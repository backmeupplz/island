{
  lib,
  stdenv,
  buildGoModule,
  fetchFromGitHub,
  go,
  ndk,
  packageName,
  minSdk,
}:
let
  version = "1.0.20230706";

  source = fetchFromGitHub {
    owner = "WireGuard";
    repo = "wireguard-android";
    tag = version;
    hash = "sha256-joG3osE2w0I8suSV5Xtptty2EeWvA2xpVeiEbdo8wcQ=";
  };

  boottimeGo = go.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [
      "${source}/tunnel/tools/libwg-go/goruntime-boottime-over-monotonic.diff"
    ];
  });

  abis = {
    arm64-v8a = {
      arch = "arm64";
      triple = "aarch64-linux-android";
    };
    x86_64 = {
      arch = "amd64";
      triple = "x86_64-linux-android";
    };
  };

  edge = ../mobile/packages/island_tunnel/go;

  toolchain = "${ndk}/toolchains/llvm/prebuilt/${stdenv.buildPlatform.parsed.kernel.name}-x86_64";

  buildAbi =
    abi:
    { arch, triple }:
    let
      clangFlags = "--target=${triple}${toString minSdk} --sysroot=${toolchain}/sysroot";
    in
    ''
      GOARCH=${arch} \
      CC="${toolchain}/bin/clang" \
      CGO_CFLAGS="${clangFlags} -O2" \
      CGO_LDFLAGS="${clangFlags} -Wl,--build-id=none -Wl,-soname=libwg-go.so" \
        go build -tags linux \
          -ldflags="-X golang.zx2c4.com/wireguard/ipc.socketDirectory=/data/data/${packageName}/cache/wireguard -buildid=" \
          -trimpath -buildvcs=false -buildmode=c-shared \
          -o "$out/${abi}/libwg-go.so"
      rm -f "$out/${abi}/libwg-go.h"
    '';
in
(buildGoModule.override { go = boottimeGo; }) {
  pname = "libwg-go";
  inherit version;
  src = source;
  modRoot = "tunnel/tools/libwg-go";
  vendorHash = "sha256-M3tQCITsXmpGDR957fPvPHjNaS7oVxelRM7jOWJB730=";

  postPatch = ''
    cp ${edge}/edge.go ${edge}/edge_test.go ${edge}/dns.go ${edge}/dns_test.go ${edge}/android/edge_android.go ${edge}/android/edge_jni.c tunnel/tools/libwg-go/
    substituteInPlace tunnel/tools/libwg-go/api-android.go \
      --replace-fail 'device.NewDevice(tun, conn.NewStdNetBind(), logger)' 'device.NewDevice(edgeFilter{tun}, conn.NewStdNetBind(), logger)'
  '';

  buildPhase = ''
    runHook preBuild
    export GOOS=android CGO_ENABLED=1
    ${lib.concatStrings (lib.mapAttrsToList buildAbi abis)}
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    runHook postInstall
  '';

  doCheck = true;
  checkPhase = ''
    runHook preCheck
    mkdir edgecheck
    cp edge.go edge_test.go dns.go dns_test.go edgecheck/
    env -u GOOS -u GOARCH -u CC -u CGO_CFLAGS -u CGO_LDFLAGS CGO_ENABLED=0 go test ./edgecheck
    rm -r edgecheck
    runHook postCheck
  '';
  dontStrip = true;
  dontPatchELF = true;
}
