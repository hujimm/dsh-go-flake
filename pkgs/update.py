#!/usr/bin/env python3
"""更新 DSH Go 预编译 Linux 归档清单（pkgs/sources.json）。

推荐通过 flake app 一站式执行（自动接续构建与 nix flake check）：
  1. 自动查找上游最新含 Linux x64 桌面包的 Release（跳过仅含 APK 的热修版）：
     nix run .#update -- --latest

  2. 指定上游 Release tag：
     nix run .#update -- --tag v2.3.0

  3. 本地试构建模式（仅在本机 pre-flight 验证，不发布、不推送）：
     nix run .#update -- --desktop <dsh-go-linux-x64-x.y.z.tar.gz>

  4. 公开发布模式（托管在本仓库 GitHub Releases 分发）：
     nix run .#update -- --desktop <dsh-go-linux-x64-x.y.z.tar.gz> --publish

依赖：nix（本地模式）；gh + nix（上游 Release / 公开发布模式）。
"""

from __future__ import annotations

import argparse
import json
import re
import subprocess
from pathlib import Path

UPSTREAM_REPO = "ccch1mneyyy/dsh-Go"
RELEASE_REPO = "hujimm/dsh-go-flake"
SYSTEM = "x86_64-linux"
VERSION_RE = re.compile(r"dsh-go-linux-(?:x64|x86_64|arm64|aarch64)-(.+)\.tar\.gz$")


def find_repo_root() -> Path:
    completed = subprocess.run(
        ["git", "rev-parse", "--show-toplevel"],
        text=True,
        capture_output=True,
    )
    if completed.returncode != 0:
        raise SystemExit("请在 dsh-go-flake 仓库内运行")
    root = Path(completed.stdout.strip())
    if not (root / "pkgs" / "sources.json").is_file():
        raise SystemExit("请在 dsh-go-flake 仓库内运行")
    return root


def run(command: list[str]) -> str:
    completed = subprocess.run(command, check=True, text=True, capture_output=True)
    return completed.stdout.strip()


def infer_version(filename: str) -> str:
    match = VERSION_RE.match(filename)
    if match is None:
        raise SystemExit(f"无法从文件名推断版本号（请传 --version）：{filename}")
    return match.group(1)


def load_sources(sources_json: Path) -> dict:
    return json.loads(sources_json.read_text(encoding="utf-8"))


def save_sources(sources_json: Path, data: dict) -> None:
    sources_json.write_text(
        json.dumps(data, indent=2, ensure_ascii=False) + "\n",
        encoding="utf-8",
    )


def convert_github_sha256_to_sri(digest: str) -> str:
    if not digest.startswith("sha256:"):
        raise SystemExit(f"Release 资产缺少 sha256 digest：{digest!r}")
    hex_digest = digest.removeprefix("sha256:")
    return run(["nix", "hash", "convert", "--hash-algo", "sha256", "--to", "sri", hex_digest])


def ensure_release_and_upload(*, repo: str, tag: str, version: str, file_path: Path) -> dict:
    exists = subprocess.run(
        ["gh", "release", "view", tag, "-R", repo],
        text=True,
        capture_output=True,
    )
    if exists.returncode == 0:
        run(["gh", "release", "upload", tag, str(file_path), "-R", repo, "--clobber"])
    else:
        notes = (
            f"Upstream [{UPSTREAM_REPO}](https://github.com/{UPSTREAM_REPO}) "
            f"`{version}` prebuilt Linux x86_64 archive mirror for `github:{repo}` "
            f"(AGPL-3.0; source code available in the upstream repository)."
        )
        cmd = [
            "gh",
            "release",
            "create",
            tag,
            str(file_path),
            "-R",
            repo,
            "--title",
            tag,
            "--notes",
            notes,
        ]
        if "-" in version:
            cmd.append("--prerelease")
        run(cmd)

    raw = run(["gh", "release", "view", tag, "-R", repo, "--json", "assets"])
    for asset in json.loads(raw).get("assets", []):
        if asset.get("name") == file_path.name:
            return asset
    raise SystemExit(f"Release {tag} 未找到已上传资产 {file_path.name}")


def handle_local_or_publish(args: argparse.Namespace, repo_root: Path) -> None:
    path = Path(args.desktop).resolve()
    if not path.is_file():
        raise SystemExit(f"文件不存在：{path}")
    version = args.version or infer_version(path.name)

    store_path = run(["nix", "store", "add-file", str(path)])
    sri_hash = run(["nix", "hash", "file", "--sri", str(path)])
    print(f"desktop: {path.name}")
    print(f"  store: {store_path}")
    print(f"  hash:  {sri_hash}")

    sources_json = repo_root / "pkgs" / "sources.json"
    data = load_sources(sources_json)

    if args.publish:
        tag = f"v{version}"
        print(f"\n正在上传归档到 {args.release_repo} Release {tag} ...")
        asset = ensure_release_and_upload(
            repo=args.release_repo,
            tag=tag,
            version=version,
            file_path=path,
        )
        remote_sri = convert_github_sha256_to_sri(asset.get("digest") or "")
        if remote_sri != sri_hash:
            raise SystemExit(
                f"远端哈希校验失败（{path.name}）：local={sri_hash} remote={remote_sri}"
            )
        data["assets"].setdefault("desktop", {})[SYSTEM] = {
            "filename": path.name,
            "url": asset["url"],
            "hash": remote_sri,
        }
        print(f"  published desktop: {asset['url']}")
    else:
        data["assets"].setdefault("desktop", {})[SYSTEM] = {
            "filename": path.name,
            "url": None,
            "hash": sri_hash,
        }

    data["version"] = version
    save_sources(sources_json, data)
    print(f"\n已更新 {sources_json.relative_to(repo_root)}（version = {version}）")


def find_linux_assets(release_assets: list[dict]) -> dict[str, dict]:
    found: dict[str, dict] = {}
    patterns = (
        ("x86_64-linux", ("dsh-go-linux-x64-", "dsh-go-linux-x86_64-")),
        ("aarch64-linux", ("dsh-go-linux-arm64-", "dsh-go-linux-aarch64-")),
    )
    for nix_system, prefixes in patterns:
        for asset in release_assets:
            name = asset.get("name", "")
            if name.endswith(".tar.gz") and any(name.startswith(p) for p in prefixes):
                found[nix_system] = asset
                break
    return found


def handle_release(args: argparse.Namespace, repo_root: Path) -> None:
    if args.latest:
        raw = run(["gh", "api", f"repos/{args.repo}/releases?per_page=30"])
        releases = json.loads(raw)
        chosen = None
        for rel in releases:
            if rel.get("draft") or rel.get("prerelease"):
                continue
            assets = find_linux_assets(rel.get("assets", []))
            if SYSTEM in assets:
                chosen = (rel["tag_name"], assets)
                break
        if chosen is None:
            raise SystemExit(f"{args.repo} 最近 30 个正式 Release 中未找到 Linux x64 .tar.gz 资产")
        tag_name, discovered = chosen
    else:
        raw = run(
            [
                "gh",
                "release",
                "view",
                args.tag,
                "-R",
                args.repo,
                "--json",
                "tagName,assets",
            ]
        )
        info = json.loads(raw)
        tag_name = info["tagName"]
        discovered = find_linux_assets(info.get("assets", []))
        if SYSTEM not in discovered:
            raise SystemExit(f"Release {tag_name} 缺少 dsh-go-linux-x64-*.tar.gz 资产")

    version = args.version or infer_version(discovered[SYSTEM]["name"])
    next_desktop: dict[str, dict] = {}
    for nix_system, asset in discovered.items():
        url = asset.get("browser_download_url") or asset.get("url")
        if not url:
            raise SystemExit(f"资产缺少下载 URL：{asset}")
        digest = asset.get("digest") or ""
        sri_hash = convert_github_sha256_to_sri(digest)
        next_desktop[nix_system] = {
            "filename": asset["name"],
            "url": url,
            "hash": sri_hash,
        }
        print(f"{nix_system}: {asset['name']} ({sri_hash})")

    sources_json = repo_root / "pkgs" / "sources.json"
    data = load_sources(sources_json)
    data["version"] = version
    data["assets"]["desktop"] = next_desktop
    save_sources(sources_json, data)
    print(f"\n已更新 {sources_json.relative_to(repo_root)}（tag = {tag_name}, version = {version}）")


def main() -> None:
    parser = argparse.ArgumentParser(description="更新 DSH Go Nix Flake 归档清单")
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--latest", action="store_true", help="扫描上游最新含 Linux x64 .tar.gz 的正式 Release")
    group.add_argument("--tag", help="指定上游 Release tag（如 v2.3.0）")
    group.add_argument("--desktop", help="本地 dsh-go-linux-x64-*.tar.gz 归档路径")

    parser.add_argument("--publish", action="store_true", help="与 --desktop 配合，上传到本仓库 Releases")
    parser.add_argument("--version", help="显式覆盖版本号（省略则从文件名推断）")
    parser.add_argument("--repo", default=UPSTREAM_REPO, help=f"上游仓库（默认 {UPSTREAM_REPO}）")
    parser.add_argument("--release-repo", default=RELEASE_REPO, help=f"镜像发布仓库（默认 {RELEASE_REPO}）")
    args = parser.parse_args()

    if args.publish and not args.desktop:
        parser.error("--publish 必须与 --desktop 配合使用")

    repo_root = find_repo_root()
    if args.desktop:
        handle_local_or_publish(args, repo_root)
    else:
        handle_release(args, repo_root)


if __name__ == "__main__":
    main()
