# AGENTS.md — dsh-go-flake

[ccch1mneyyy/dsh-Go](https://github.com/ccch1mneyyy/dsh-Go) 桌面客户端的 Nix Flake 仓库，直接打包上游官方发布的预编译 Linux 归档。

## 架构约定

- **`pkgs/sources.json` + `pkgs/source.nix`**：数据与逻辑分离。清单仅存 `version` 与各架构 `filename`/`url`/`hash`；`url` 为空时通过 `requireFile` 回退（覆写 `meta.license = lib.licenses.agpl3Only`）。
- **`pkgs/desktop.nix`**：
  - 设 `dontAutoPatchelf = true`、`dontPatchELF = true`、`dontStrip = true`、`dontWrapGApps = true`：严禁对 Flutter AOT 快照 `lib/libapp.so` 执行 `patchelf` 或 `strip`，也不允许 `wrapGAppsHook3` 改名 `libexec/dsh-go/dsh_go`（需保持 `/proc/self/exe` 定位同级 `data/` 与 `lib/`）。
  - 在 `installPhase` 中删除上游从 Ubuntu 打包进来的 6 个系统库（`libayatana-appindicator3.so.1`、`libayatana-indicator3.so.7`、`libayatana-ido3-0.4.so.0`、`libdbusmenu-glib.so.4`、`libdbusmenu-gtk3.so.4`、`libsecret-1.so.0`），统一链接到 nixpkgs 版本避免 GTK3/GLib ABI 冲突。
  - 通过 `autoPatchelfIgnoreMissingDeps = [ "libjvm.so" ]` 忽略 `libdartjni.so`（Flutter `jni` 插件带入的 Android/JVM 桥接库）在 Linux 桌面端不存在的 `libjvm.so`。
  - 仅在 `$out/bin/dsh-go` 生成单层 `makeWrapper`，透传 `gappsWrapperArgs` 并补充 `glib`（`gdbus` 供 `window.dart` 探测 `StatusNotifierWatcher` 托盘服务）与 `xdg-utils`。
  - `buildInputs` 已按 `nix-store -q --references` 审计收敛；升级版本后如遇缺失 `.so`，只补实际需要的顶层 nixpkgs 属性（不用已弃用的 `xorg.*`）。
- **`checks.nix`**：`desktop-smoke` 校验入口文件、内嵌 Node 22、6 个 Ubuntu 库已删除、桌面项与图标；`desktop-closure-budget` 限制总 NAR 体积不超过 `860 MiB`（`2.3.0` 实测约 `740 MiB`）。

## 升级流程

1. 上游热修 Release 经常只附带 Android APK，`nix run .#update -- --latest`（以及 `.github/workflows/update.yml` 每日定时任务）会自动向前扫描最近 30 个正式 Release，选取最新含 `dsh-go-linux-x64-*.tar.gz` 的版本。
2. `nix run .#update` 会依次更新 `pkgs/sources.json`、构建 `.#dsh-go` 并运行 `nix flake check -L`（不自动提交）。
3. 提交前确保 `nix fmt -- --check $(git ls-files '*.nix')` 与 `nix develop -c sh -c 'statix check . && deadnix .'` 全部通过，且无 `./result` 残留。
