# dsh-go-flake

[DSH Go](https://github.com/ccch1mneyyy/dsh-Go)（DeepSeek Harness 跨端伴侣桌面客户端）的非官方 Nix Flake（`github:hujimm/dsh-go-flake`），直接基于上游官方 Release 预编译 Linux 归档构建：

| 产物 | 说明 | 闭包大小 |
| --- | --- | --- |
| `dsh-go`（`default`） | Flutter GTK3 桌面 GUI（含内嵌 Node 22 与 `x-scheme-handler/dshgo` 桌面入口，`x86_64-linux`） | 约 740 MiB |

许可与上游一致，见 [LICENSE](./LICENSE)（AGPL-3.0）。本项目仅提供 Nix 打包与 CI 验证，非 DeepSeek 或 DSH Go 官方仓库。

## 快速开始

### 1. 直接运行

```sh
nix run github:hujimm/dsh-go-flake
```

### 2. 在 NixOS / Home Manager 中引用

```nix
# flake.nix
inputs.dsh-go = {
  url = "github:hujimm/dsh-go-flake";
  inputs.nixpkgs.follows = "nixpkgs";
};
```

```nix
{ inputs, pkgs, ... }: {
  nixpkgs.overlays = [ inputs.dsh-go.overlays.default ];
  environment.systemPackages = [ pkgs.dsh-go ];
}
```

## 使用说明

- **复用本机数据**：启动后直接读取 `~/.dsh-go/agents/host.json`，自动接管本机已有的 `dsh-go` Agent 主机、DSH 会话、ACP 后端与蜂巢房间。
- **内嵌运行时**：归档内自带 Node 22（`libexec/dsh-go/data/node/node`），已按 NixOS 动态链接环境修补；手机扫码配对与局域网网关均正常工作。
- **桌面集成**：包含 `io.github.ccch1mneyyy.dsh_go.desktop`、256×256 应用图标及 `x-scheme-handler/dshgo` URI 注册，支持从应用菜单或命令行 `dsh-go` 启动；wrapper 已补入 `glib`（`gdbus`）与 `xdg-utils`，确保精简桌面环境下托盘状态探测与外部打开链接正常。
- **升级与 GC 提示**：如果开启了后台自启并执行过 `nix-collect-garbage` 回收旧世代，重开一次 `dsh-go` 窗口即可自动刷新指向新 store 路径的内嵌 Node（也可通过 `DSH_BUNDLED_NODE` 显式覆盖）。

## 更新清单

仓库已配置 `.github/workflows/update.yml` 每日定时检查上游新版本并在有新 Linux x64 归档时自动开 PR。手动更新可执行：

```sh
# 自动查找上游最新包含 Linux x64 .tar.gz 的正式 Release（跳过仅含 APK 的热修版）
nix run .#update -- --latest

# 指定上游 tag
nix run .#update -- --tag v2.3.0
```

## 验收与检查

```sh
nix flake check -L
nix fmt -- --check $(git ls-files '*.nix')
nix develop -c sh -c 'statix check . && deadnix .'
```
