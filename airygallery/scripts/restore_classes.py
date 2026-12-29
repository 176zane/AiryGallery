#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
============================================================
类名混淆「反向」还原脚本
============================================================
作用：
    读取与 obfuscate_classes.py 同一份配置
    `scripts/class_rename_config.yaml`，
    将其中 "原类名: 德语类名" 的映射 **反转**，对工程做：

        德语类名 -> 原类名

    实际效果：把 obfuscate_classes.py 改过的所有源文件
    （Pods/SwifterKnife、Pods/SwiftyTiger、Pods/SwiftyNetwork、
    Pods/SwiftyIssued、Pods/SwiftyIAP、AiryGallery/）
    一次性还原回混淆前的状态。

设计要点（与 obfuscate_classes.py 完全一致以保证可逆）：
    1. **复用同一份 YAML**：单一事实来源，不存在双份配置漂移。
    2. **整词边界 \b**：避免 "Pilha" 误中 "PilhaInternaUsuario" 等。
    3. **一次性正则交替 + 长度降序**：每个字符位置最多被替换一次，
       不会出现链式替换污染。
    4. **写入前自动 chmod +w**：CocoaPods 默认把 Pods/ 源文件设为
       只读 (0o444)，否则 open(..., "w") 会抛 PermissionError。
    5. **写入失败汇总 + 非零退出码**：不会"看似成功实则没改"。

用法：
    cd /Users/liyang/Desktop/airygallery
    python3 scripts/restore_classes.py            # 真实执行（会二次确认）
    python3 scripts/restore_classes.py --dry-run  # 仅预览，不修改文件
    python3 scripts/restore_classes.py --yes      # 跳过确认直接执行

注意：
    本脚本与 obfuscate_classes.py 互为逆操作，多次反复执行
    都是幂等的（再次执行时若工程里已经没有需替换的标识符，
    扫描后不会改任何文件）。
============================================================
"""

import argparse                             # 命令行参数解析
import os                                   # 文件系统遍历
import sys                                  # 退出码
from typing import Dict, List, Set, Tuple

# ------------------------------------------------------------
# 直接复用 obfuscate_classes.py 中已经实现并验证过的:
#   - PROJECT_ROOT / TARGET_DIRS / SOURCE_FILE_EXTS / SKIP_DIR_PARTS
#   - load_rename_map  : YAML 解析
#   - validate_mapping : 配置合法性校验
#   - build_pattern    : 一次性安全替换正则
#   - iter_source_files: 文件遍历
#   - process_file     : 含 chmod +w 的安全单文件替换
# 这样能确保正向 / 反向两个方向使用完全相同的引擎，避免行为漂移。
# ------------------------------------------------------------
SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
if SCRIPT_DIR not in sys.path:
    sys.path.insert(0, SCRIPT_DIR)

from obfuscate_classes import (             # noqa: E402  (路径插入后再导入)
    CONFIG_PATH,
    PROJECT_ROOT,
    TARGET_DIRS,
    build_pattern,
    iter_source_files,
    load_rename_map,
    process_file,
    validate_mapping,
)


# ------------------------------------------------------------
# 反向映射构建
# ------------------------------------------------------------

def build_reverse_mapping(forward: Dict[str, str]) -> Dict[str, str]:
    """
    将 {原类名: 德语类名} 反转为 {德语类名: 原类名}。

    校验：
        - 反转后不能出现一个 key 对应多个不同 value
          （即原 mapping 中不能有两个 old 映射到同一个 new，
          否则反转回去会有歧义）。
        - 反转后再走一次 validate_mapping，等同于检查
          原始 mapping 的"双向可逆性"。
    """
    reverse: Dict[str, str] = {}
    duplicates: Dict[str, List[str]] = {}

    for old, new in forward.items():
        if new in reverse and reverse[new] != old:
            duplicates.setdefault(new, [reverse[new]]).append(old)
        else:
            reverse[new] = old

    if duplicates:
        details = "\n".join(
            f"  德语类名 {n!r} 同时反向映射到 {ks}"
            for n, ks in duplicates.items()
        )
        raise ValueError(
            "配置错误: 正向映射中存在多个原类名映射到同一个德语类名，"
            f"无法反向：\n{details}"
        )

    return reverse


# ------------------------------------------------------------
# 主流程
# ------------------------------------------------------------

def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="将 obfuscate_classes.py 的德语类名混淆"
                    "反向还原为原类名。",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="只统计将会发生的还原，不写回任何文件。",
    )
    parser.add_argument(
        "--yes", "-y",
        action="store_true",
        help="跳过执行前的二次确认。",
    )
    parser.add_argument(
        "--config",
        default=CONFIG_PATH,
        help=f"指定 YAML 配置路径，默认 {CONFIG_PATH}",
    )
    return parser.parse_args()


def main() -> int:
    args = parse_args()

    # ---- step 1. 加载并校验正向映射 ----
    try:
        forward_mapping = load_rename_map(args.config)
    except Exception as e:
        print(f"[致命] 加载配置失败: {e}", file=sys.stderr)
        return 2

    if not forward_mapping:
        print("[致命] 未读取到任何映射条目，请检查 YAML 配置。", file=sys.stderr)
        return 2

    try:
        validate_mapping(forward_mapping)
    except ValueError as e:
        print(f"[致命] {e}", file=sys.stderr)
        return 2

    # ---- step 2. 反转映射并再次校验（保证可逆） ----
    try:
        reverse_mapping = build_reverse_mapping(forward_mapping)
        validate_mapping(reverse_mapping)
    except ValueError as e:
        print(f"[致命] {e}", file=sys.stderr)
        return 2

    pattern = build_pattern(reverse_mapping)

    print(f"已加载 {len(forward_mapping)} 条正向映射，"
          f"反转得到 {len(reverse_mapping)} 条还原映射。")
    print("扫描根目录:")
    for d in TARGET_DIRS:
        marker = "✓" if os.path.isdir(d) else "✗（不存在）"
        print(f"  {marker} {d}")

    # ---- step 3. 收集文件 ----
    files = iter_source_files(TARGET_DIRS)
    print(f"将扫描 {len(files)} 个源文件 (.swift/.h/.m/.mm)。")

    if args.dry_run:
        print("\n*** DRY-RUN 模式：不会修改任何文件。***\n")
    elif not args.yes:
        confirm = input(
            "本次操作将把 [德语类名] 全部还原为 [原类名]，继续？(yes/N): "
        ).strip().lower()
        if confirm not in ("y", "yes"):
            print("已取消。")
            return 0

    # ---- step 4. 逐文件还原 ----
    total_files_changed = 0
    total_replacements = 0
    failed_files: List[str] = []                              # 写入失败的文件列表
    aggregated_hits: Dict[str, int] = {}

    for path in files:
        hits, per_key = process_file(
            path,
            pattern,
            reverse_mapping,
            args.dry_run,
        )
        rel_path = os.path.relpath(path, PROJECT_ROOT)
        if hits == -1:
            failed_files.append(rel_path)
        elif hits > 0:
            total_files_changed += 1
            total_replacements += hits
            for k, v in per_key.items():
                aggregated_hits[k] = aggregated_hits.get(k, 0) + v
            print(f"  [{hits:>4} 处] {rel_path}")

    # ---- step 5. 汇总 ----
    print("\n========== 完成 ==========")
    print(f"还原文件数: {total_files_changed}")
    print(f"还原总次数: {total_replacements}")
    if failed_files:
        print(f"\n[严重] 写回失败 {len(failed_files)} 个文件：")
        for p in failed_files:
            print(f"   ✗ {p}")
        print("→ 这些文件未被还原，请检查权限/磁盘后重新执行本脚本。")

    if aggregated_hits:
        print("\n按类名命中次数 Top 30:")
        top = sorted(aggregated_hits.items(), key=lambda kv: kv[1], reverse=True)[:30]
        for german, n in top:
            print(f"  {german:35s} -> {reverse_mapping[german]:35s}  x {n}")

        unused = sorted(set(reverse_mapping.keys()) - set(aggregated_hits.keys()))
        if unused:
            print(f"\n以下 {len(unused)} 个还原映射在工程中未命中（可能这些类型从未被使用，可忽略）:")
            for k in unused:
                print(f"  - {k}")

    if args.dry_run:
        print("\n[DRY-RUN] 未写回任何文件。如需真正执行，请去掉 --dry-run。")
    else:
        print("\n请立刻执行：")
        print("  1) 在 Xcode 中 Clean Build Folder (Cmd+Shift+K) 并重新编译验证；")
        print("  2) 验证通过后立即 git commit Pods/ 与 AiryGallery/ 的改动。")
        print("\n如需再次混淆，请执行：")
        print("  python3 scripts/obfuscate_classes.py")

    return 4 if failed_files else 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        print("\n已被用户中断。", file=sys.stderr)
        sys.exit(130)
