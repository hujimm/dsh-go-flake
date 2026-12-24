{
  pkgs,
  self,
  system,
  nixpkgs,
  source,
}:
# Flake 自动化验收：运行时冒烟测试与闭包体积预算。
# 升级若超预算，先审计闭包再调整。
let
  mib = 1024 * 1024;
  # 实测 2.3.0 约 740 MiB，按约 1.15x 预留预算。
  desktopClosureBudgetBytes = 860 * mib;

  sysPkgs = self.packages.${system};
  hasDesktop = sysPkgs ? dsh-go;

  mkBudgetCheck =
    name: drv: budgetBytes:
    let
      info = pkgs.closureInfo { rootPaths = [ drv ]; };
    in
    pkgs.runCommand name { } ''
      actual=$(cat ${info}/total-nar-size)
      if [ "$actual" -gt ${toString budgetBytes} ]; then
        echo "${name}: 闭包体积 $actual 字节超过预算 ${toString budgetBytes} 字节"
        exit 1
      fi
      touch "$out"
    '';
in
nixpkgs.lib.optionalAttrs (source.hasRemoteUrl && hasDesktop) {
  inherit (sysPkgs) dsh-go;

  desktop-smoke = pkgs.runCommand "dsh-go-desktop-smoke" { } ''
    appDir="${sysPkgs.dsh-go}/libexec/dsh-go"
    test -x "$appDir/dsh_go"
    test -e "$appDir/lib/libapp.so"
    test ! -e "$appDir/.dsh_go-wrapped"

    # 确保上游 Ubuntu 打包的 6 个系统库已被移除，避免与 nixpkgs GTK3/GLib 混用。
    for so in \
      libayatana-appindicator3.so.1 \
      libayatana-indicator3.so.7 \
      libayatana-ido3-0.4.so.0 \
      libdbusmenu-glib.so.4 \
      libdbusmenu-gtk3.so.4 \
      libsecret-1.so.0; do
      test ! -e "$appDir/lib/$so"
    done

    node_ver="$("$appDir/data/node/node" --version)"
    grep -qE '^v22\.' <<< "$node_ver"

    test -f "${sysPkgs.dsh-go}/share/applications/io.github.ccch1mneyyy.dsh_go.desktop"
    test -f "${sysPkgs.dsh-go}/share/icons/hicolor/256x256/apps/io.github.ccch1mneyyy.dsh_go.png"

    grep -q "$appDir/dsh_go" "${sysPkgs.dsh-go}/bin/dsh-go"
    grep -q 'xdg-utils' "${sysPkgs.dsh-go}/bin/dsh-go"
    glib_bin="$(grep -oE '/nix/store/[^:'"'"'"]*glib[^:'"'"'"]*/bin' "${sysPkgs.dsh-go}/bin/dsh-go" | head -n 1)"
    test -n "$glib_bin"
    test -x "$glib_bin/gdbus"
    touch "$out"
  '';

  desktop-closure-budget =
    mkBudgetCheck "dsh-go-desktop-closure-budget" sysPkgs.dsh-go
      desktopClosureBudgetBytes;
}
