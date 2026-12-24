{
  lib,
  stdenv,
  autoPatchelfHook,
  wrapGAppsHook3,
  makeWrapper,
  copyDesktopItems,
  makeDesktopItem,
  callPackage,
  # Flutter GTK3 核心与插件运行库（已按 nix-store -q --references 审计收敛）
  atk,
  ayatana-ido,
  cairo,
  fontconfig,
  gdk-pixbuf,
  glib,
  glib-networking,
  gsettings-desktop-schemas,
  gtk3,
  harfbuzz,
  libayatana-appindicator,
  libayatana-indicator,
  libdbusmenu-gtk3,
  libdrm,
  libepoxy,
  libgbm,
  libpulseaudio,
  libsecret,
  libx11,
  libxcomposite,
  libxdamage,
  libxext,
  libxfixes,
  libxrandr,
  pango,
  xdg-utils,
}:
# DSH Go 桌面客户端（直接打包上游预编译 Linux 归档，包含 Flutter GTK3 主程序与内嵌 Node 22）。
let
  source = callPackage ./source.nix { };
in
stdenv.mkDerivation {
  pname = "dsh-go";
  version = source.versionFor "desktop" stdenv.hostPlatform.system;

  src = source.getAsset "desktop" stdenv.hostPlatform.system;

  nativeBuildInputs = [
    autoPatchelfHook
    wrapGAppsHook3
    makeWrapper
    copyDesktopItems
  ];

  buildInputs = [
    atk
    ayatana-ido
    cairo
    fontconfig
    gdk-pixbuf
    glib
    glib-networking
    gsettings-desktop-schemas
    gtk3
    harfbuzz
    libayatana-appindicator
    libayatana-indicator
    libdbusmenu-gtk3
    libdrm
    libepoxy
    libgbm
    libpulseaudio
    libsecret
    libx11
    libxcomposite
    libxdamage
    libxext
    libxfixes
    libxrandr
    pango
    stdenv.cc.cc.lib
  ];

  # 禁止默认 autoPatchelf / shrinkRpath / strip 处理 libapp.so（Flutter AOT 快照经 patchelf 会损坏），
  # 也不让 wrapGAppsHook3 改名 libexec 下的可执行文件（需保持 /proc/self/exe 定位同级 data/ 和 lib/）。
  dontAutoPatchelf = true;
  dontPatchELF = true;
  dontStrip = true;
  dontWrapGApps = true;
  autoPatchelfFlags = [ "--preserve-origin" ];
  # libdartjni.so 为 Flutter jni 插件带入的 Android/JVM 桥接库，Linux 桌面端不加载 JVM。
  autoPatchelfIgnoreMissingDeps = [ "libjvm.so" ];
  dontConfigure = true;
  dontBuild = true;

  installPhase = ''
    runHook preInstall

    local appDir="$out/libexec/dsh-go"
    mkdir -p "$appDir" "$out/bin"
    cp -a dsh_go lib data "$appDir/"

    # 移除上游从 Ubuntu 打包进来的 6 个系统库，避免与 nixpkgs GTK3/GLib ABI 混用冲突。
    rm -f \
      "$appDir/lib/libayatana-appindicator3.so.1" \
      "$appDir/lib/libayatana-indicator3.so.7" \
      "$appDir/lib/libayatana-ido3-0.4.so.0" \
      "$appDir/lib/libdbusmenu-glib.so.4" \
      "$appDir/lib/libdbusmenu-gtk3.so.4" \
      "$appDir/lib/libsecret-1.so.0"

    install -Dm644 data/flutter_assets/desktop/app_icon.png \
      "$out/share/icons/hicolor/256x256/apps/io.github.ccch1mneyyy.dsh_go.png"

    runHook postInstall
  '';

  postFixup = ''
    local appDir="$out/libexec/dsh-go"
    local patchTargets=()

    for so in "$appDir/lib"/*.so "$appDir/lib"/*.so.*; do
      [ -e "$so" ] || continue
      if [ "$(basename "$so")" = "libapp.so" ]; then
        continue
      fi
      patchTargets+=("$so")
    done

    addAutoPatchelfSearchPath "$appDir/lib"
    autoPatchelf -- "$appDir/dsh_go" "$appDir/data/node/node" "''${patchTargets[@]}"

    # 上游 window.dart 启动时调用 gdbus 探测 StatusNotifierWatcher，补入 glib.bin 避免精简环境下托盘失效。
    makeWrapper "$appDir/dsh_go" "$out/bin/dsh-go" \
      "''${gappsWrapperArgs[@]}" \
      --prefix PATH : "${
        lib.makeBinPath [
          glib
          xdg-utils
        ]
      }"
  '';

  desktopItems = [
    (makeDesktopItem {
      name = "io.github.ccch1mneyyy.dsh_go";
      exec = "dsh-go %U";
      icon = "io.github.ccch1mneyyy.dsh_go";
      desktopName = "DSH Go";
      comment = "DeepSeek Harness desktop companion";
      categories = [
        "Development"
        "Utility"
        "Network"
      ];
      startupWMClass = "io.github.ccch1mneyyy.dsh_go";
      mimeTypes = [ "x-scheme-handler/dshgo" ];
      terminal = false;
    })
  ];

  meta = source.meta // {
    description = "DSH Go 桌面客户端（DeepSeek Harness 跨端伴侣，Flutter GUI）";
    mainProgram = "dsh-go";
    platforms = source.platformsFor "desktop";
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
}
