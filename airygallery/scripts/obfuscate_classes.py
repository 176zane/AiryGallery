#!/usr/bin/env python3
# -*- coding: utf-8 -*-
# 文件级 docstring 使用 raw string，避免其中含有 \( 等被 Python 视作
# 无效转义而触发 SyntaxWarning。
r"""
============================================================
类名混淆脚本（SwifterKnife / SwiftyTiger / SwiftyNetwork / SwiftyIssued / SwiftyIAP）
============================================================
功能：
    根据 `scripts/class_rename_config.yaml` 中配置的 "原类名: 德语类名"
    映射表，对以下目录中的所有 .swift / .h / .m 源文件执行
    "按整词边界（\b）的一次性安全替换"：

        1. Pods/SwifterKnife/SwifterKnife/Classes
        2. Pods/SwiftyTiger/SwiftyTiger/Classes
        3. Pods/SwiftyNetwork/SwiftyNetwork/Classes
        4. Pods/SwiftyIssued/SwiftyIssued/Classes
        5. Pods/SwiftyIAP/SwiftyIAP/Classes
        6. AiryGallery/                     （主工程源代码）

    脚本保证项目能正常编译运行：
        - 使用 \b 边界，"App" 不会匹配 "AppDelegate"。
        - 所有映射构建为单条交替正则、按长度降序排列，因此
          "JSONError" 永远先于 "JSON" 匹配，且每个字符位置只
          会被替换一次（不会出现 "ErroObjetoJSON" 被二次
          替换为 "JSONObjektObjekt" 的链式污染）。
        - 跳过本地化字符串、xib/storyboard、plist、xcassets、
          锁文件、构建产物等非源码文件，避免文案被误改。
        - **关键：源代码文件内部** 也会跳过以下"非标识符"区域，
          确保字符串字面量、注释、import 行中的同名文本不会被改写：
            * 双引号字符串      e.g.  "App"        -> 保持 "App"
            * 多行字符串        e.g.  triple-quoted strings (Swift)
            * 扩展定界字符串    e.g.  #"..."#  ##"..."##
            * 单行注释          e.g.  // App is short for Application
            * 块注释            e.g.  /* App ... */
            * 模块导入          e.g.  import Network -> 保持 import Network
                              （Apple 的 Network 框架不会被换成项目里的同名类型）
            * Obj-C 头导入      e.g.  #import <Foundation/Foundation.h>
        - **Swift 字符串插值 \(...) 内部依然会被替换**，因为插值里
          是真实的 Swift 代码，例如：
              "\(Tiger.logTime) "  ->  "\(Raubkatze.logTime) "
          实现上，命中字符串后会进入插值扫描器，按括号配对找出每个
          \(...) / \#(...) / \##(...) 的表达式部分，再把表达式递归
          交给同一个替换引擎，从而支持嵌套（字符串里的字符串、
          字符串里的注释等）。仅 .swift 文件启用插值处理；.h/.m
          没有 \(...) 语义，整段字符串原样保留。

用法：
    cd /Users/liyang/Desktop/airygallery
    python3 scripts/obfuscate_classes.py            # 真实执行（会二次确认）
    python3 scripts/obfuscate_classes.py --dry-run  # 仅预览，不修改文件
    python3 scripts/obfuscate_classes.py --yes      # 跳过确认直接执行

如需回滚：
    使用配套脚本 `scripts/restore_classes.py`，它会读取同一份
    YAML 配置，做反向替换 (德语类名 -> 原类名)。

执行后：
    1. 立即提交 Pods/ 和 AiryGallery/ 的改动到 git；
    2. 不要再次 `pod install`，否则原始库源码会被还原。
============================================================
"""

import argparse              # 命令行参数解析
import os                    # 文件系统遍历
import re                    # 正则替换
import sys                   # 退出码 / 错误输出
from typing import Dict, List, Set, Tuple


# ------------------------------------------------------------
# 1. 路径常量（基于本脚本所在目录推断工程根目录）
# ------------------------------------------------------------

# 本脚本位于 <PROJECT_ROOT>/scripts/obfuscate_classes.py
SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
PROJECT_ROOT = os.path.abspath(os.path.join(SCRIPT_DIR, os.pardir))

# YAML 配置文件路径
CONFIG_PATH = os.path.join(SCRIPT_DIR, "class_rename_config.yaml")

# 需要扫描并替换的根目录（相对工程根目录）
# 说明：本项目依赖 SwifterKnife / SwiftyTiger / SwiftyNetwork /
#       SwiftyIssued / SwiftyIAP，主工程源码目录为 AiryGallery/。
#       Common / General 里的类型也在这份映射里，调用点分散在整个主工程，
#       所以扫描整个 AiryGallery/，不能只扫这两个文件夹。
TARGET_DIRS = [
    os.path.join(PROJECT_ROOT, "Pods", "SwifterKnife",  "SwifterKnife",  "Classes"),
    os.path.join(PROJECT_ROOT, "Pods", "SwiftyTiger",   "SwiftyTiger",   "Classes"),
    os.path.join(PROJECT_ROOT, "Pods", "SwiftyNetwork", "SwiftyNetwork", "Classes"),
    os.path.join(PROJECT_ROOT, "Pods", "SwiftyIssued",  "SwiftyIssued",  "Classes"),
    os.path.join(PROJECT_ROOT, "Pods", "SwiftyIAP",     "SwiftyIAP",     "Classes"),
    os.path.join(PROJECT_ROOT, "AiryGallery"),
]

# 要处理的源代码文件后缀（小写）
SOURCE_FILE_EXTS = {".swift", ".h", ".m", ".mm"}

# 要明确跳过的目录（含子路径片段即跳过），
# 防止误改本地化资源、构建产物、xcassets 等
#
# 注意：
#   - 是否要进入某目录的判断在 iter_source_files 中通过
#     `dirnames[:] = [d for d in dirnames if d not in SKIP_DIR_PARTS]` 完成；
#     一旦目录名匹配，整棵子树都不会被遍历。
#   - 因此这里只能放"整个子树都不该处理"的目录。如果某个目录里既有
#     代码（.swift 等）又有资源（.json/.jpg/...），就 *不能* 把它放在
#     这里——文件后缀过滤 (SOURCE_FILE_EXTS) 已经能保证非源码文件不
#     被读取，资源文件不会被误改。
#
#   ✗ 不要再加 "Lottie" / "foodLoading"：项目里
#     AiryGallery/General/Tool/Lotties.swift
#     既可能包含要混淆的代码，旁边也可能夹杂动画 JSON / 图片资源。
#     把整棵资源目录跳过会导致源码漏改；而资源本身因为不是
#     .swift/.h/.m/.mm，不会被扫描，无需在此额外排除。
SKIP_DIR_PARTS = {
    ".git",
    "build",
    "DerivedData",
    "Pods.xcodeproj",
    "Assets.xcassets",
    "lottie-ios",              # Pods 里的 Lottie 三方库，不在替换范围
    "en.lproj",
    "Base.lproj",
    "Headers",                 # Pods/Headers 仅符号链接
    "Local Podspecs",
    "Target Support Files",
}


# ------------------------------------------------------------
# 2. YAML 解析（轻量手写解析器，避免依赖 PyYAML）
# ------------------------------------------------------------

def load_rename_map(yaml_path: str) -> Dict[str, str]:
    """
    解析配置 YAML，返回 {原类名: 新类名} 字典。

    本脚本只用到 `codes:` 块下面 "key: value" 这一种最简形式，
    因此使用手写解析器即可，避免引入第三方依赖。

    支持：
        - # 整行注释
        - 行尾 # 注释
        - 缩进的 "OldName: NewName"
    """
    if not os.path.isfile(yaml_path):
        raise FileNotFoundError(f"找不到配置文件: {yaml_path}")

    mapping: Dict[str, str] = {}
    in_codes_block = False

    # 合法 Swift 标识符的简化正则（首字符字母/下划线，后续字母/数字/下划线）
    ident_re = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*$")

    with open(yaml_path, "r", encoding="utf-8") as f:
        for raw_line in f:
            # 去掉行尾换行
            line = raw_line.rstrip("\n").rstrip("\r")

            # 跳过空行与整行注释
            stripped = line.strip()
            if not stripped or stripped.startswith("#"):
                continue

            # 进入/退出 codes 块判定
            if stripped.startswith("codes:"):
                in_codes_block = True
                continue

            # 顶层非缩进键意味着 codes 块结束（本配置只用一个块，但保险起见）
            if not raw_line.startswith((" ", "\t")) and ":" in stripped:
                # 例如未来出现 "other_section:" 顶级键
                in_codes_block = stripped.startswith("codes:")
                continue

            if not in_codes_block:
                continue

            # 去掉行尾注释，例如 "Tiger: Raubkatze   # 入口枚举"
            comment_idx = line.find("#")
            if comment_idx >= 0:
                line = line[:comment_idx]

            # 解析 "key: value"
            if ":" not in line:
                continue
            key_part, value_part = line.split(":", 1)
            old_name = key_part.strip()
            new_name = value_part.strip()

            if not old_name or not new_name:
                continue

            # 严格校验，避免 YAML 中混入非法标识符导致替换出乱码
            if not ident_re.match(old_name):
                print(f"[警告] 跳过非法 Swift 标识符 key: {old_name!r}", file=sys.stderr)
                continue
            if not ident_re.match(new_name):
                print(f"[警告] 跳过非法 Swift 标识符 value: {new_name!r}", file=sys.stderr)
                continue

            # 重复 key 检查（YAML 字典语义本身不允许重复）
            if old_name in mapping and mapping[old_name] != new_name:
                print(
                    f"[警告] 重复 key {old_name!r}: 之前映射为 "
                    f"{mapping[old_name]!r}，现覆盖为 {new_name!r}",
                    file=sys.stderr,
                )

            mapping[old_name] = new_name

    return mapping


def validate_mapping(mapping: Dict[str, str]) -> None:
    """
    校验映射的合理性，提前发现可能引发问题的配置：

        1. 不允许 old == new（无意义映射）
        2. 不允许两个不同的 old 映射到同一个 new
           （否则两个原类型会产生新的命名冲突）
        3. 不允许 new 出现在 old 集合中
           （比如 Header → Cabecera，但又有 Cabecera → ??，会被链式替换）
    """
    olds: Set[str] = set(mapping.keys())
    new_to_olds: Dict[str, List[str]] = {}

    for old, new in mapping.items():
        if old == new:
            raise ValueError(f"配置错误: {old!r} 的新旧名称相同")
        new_to_olds.setdefault(new, []).append(old)

    duplicate_news = {n: ks for n, ks in new_to_olds.items() if len(ks) > 1}
    if duplicate_news:
        details = "\n".join(
            f"  新类名 {n!r} 同时被 {ks} 占用" for n, ks in duplicate_news.items()
        )
        raise ValueError(f"配置错误: 多个原类名映射到同一个新类名:\n{details}")

    leaks = sorted(set(mapping.values()) & olds)
    if leaks:
        raise ValueError(
            "配置错误: 新类名集合与原类名集合存在交集（会导致链式替换）："
            f" {leaks}"
        )


# ------------------------------------------------------------
# 3. 构建一次性安全替换正则
# ------------------------------------------------------------

# ----- "跳过区域" 子模式 -----
# 这些子模式合在一起匹配 "源代码中所有不应被改写的文本片段"：
#   1. 字符串字面量（任何形式，含插值结构）
#   2. 注释（单行 / 块）
#   3. import / @import / #import 整行
#
# 每个子模式都使用 "尽量精确、不跨边界" 的写法，避免 catastrophic
# backtracking。整体被放在替换正则的第一条分支 (?P<skip>...)，匹配到
# 时回调函数：
#   - 字符串字面量 → 进入 _process_string_interpolation 处理插值；
#   - 注释 / import / 非 Swift 文件 → 整段原样返回。
#
# ⚠️ 字符串子模式必须显式承认 Swift 字符串插值 \(...) 是字符串内容的
#    一部分（含一层嵌套字符串和一层嵌套括号），否则形如
#    `"\("foo".talocal) \(x)"` 的合法 Swift 代码会被在内层 `"` 处
#    被误判为字符串结束，从而引发链式错位。

# ---- 普通字符串内部允许的"段" ----
#   注意：alternation 顺序很重要 —— 因为 \\.（转义对）会贪婪吃掉
#   "反斜杠 + 任意单字符"，如果排在最前面，遇到 \( 会被它吃成转义，
#   导致后续 ( ... ) 不再被识别为插值表达式。所以必须把"插值段"放
#   在最前面，让它先于通用转义对尝试匹配。
#
#   顺序：
#     ① 字符串插值段 \(...) / \#(...) / \##(...)（必须最优先尝试）
#        - 表达式内部允许：普通字符（不含 () "）/ 嵌套的简单字符串 /
#          单层括号嵌套（同样允许嵌套字符串）
#        - 这样能覆盖 `"\("a".x)"`、`"\(foo("b"))"` 等真实代码
#     ② 通用转义对 \\.（\" \\ \n \\\\ 等）
#     ③ 普通字符（不是 " \ \n）
_STRING_INNER = (
    r'(?:'
    # ① 必须排在最前：插值段
    r'\\#*\('
        r'(?:'
            r'[^()"]'
            r'|'
            r'"(?:\\.|[^"\\\n])*"'
            r'|'
            r'\((?:[^()"]|"(?:\\.|[^"\\\n])*")*\)'
        r')*'
    r'\)'
    r'|'
    # ② 通用转义对
    r'\\.'
    r'|'
    # ③ 普通字符
    r'[^"\\\n]'
    r')'
)

_SKIP_REGION_PATTERN = (
    # ---- ① Swift 多行字符串 """ ... """（含换行，使用最短匹配） ----
    r'"""[\s\S]*?"""'
    r'|'
    # ---- ② Swift 扩展定界字符串 #"..."# / ##"..."## 等 ----
    #   说明：Swift 允许 #...# / ##...## 包裹字符串，里面无需转义。
    #   这里只支持单行扩展定界字符串（最常见用法）。
    r'#+"(?:[^"\n]|"(?!#))*?"#+'
    r'|'
    # ---- ③ 普通双引号字符串（Swift / Obj-C / C） ----
    #   允许字符串内出现转义、插值段、普通字符；不跨行；
    #   未转义且不属于插值段的 " 才视为字符串结束。
    rf'"{_STRING_INNER}*"'
    r'|'
    # ---- ④ 单行注释 //... ----
    r'//[^\n]*'
    r'|'
    # ---- ⑤ 块注释 /* ... */（含换行，最短匹配） ----
    r'/\*[\s\S]*?\*/'
    r'|'
    # ---- ⑥ Swift / Obj-C 模块导入语句 ----
    #   匹配 "import Foo"、"import Foo.Bar"、"@import Foo"。
    #   只匹配 "import + 模块名" 的部分（不吞掉换行），保证后续
    #   同行的代码（极少见，但合法）仍能被正常扫描。
    r'\bimport\s+[A-Za-z_][A-Za-z0-9_.]*'
    r'|'
    # ---- ⑦ Obj-C 头导入 #import <Foundation/Foundation.h> ----
    #   "..." 形式已被子模式 ③ 覆盖，这里只补 <...> 形式。
    r'#\s*import\s*<[^>\n]+>'
)


def build_pattern(mapping: Dict[str, str]) -> re.Pattern:
    # raw docstring：内含 \b 等会被 Python 视作无效转义的转义序列
    r"""
    构建一次性"跳过区域 + 标识符替换"正则：

        (?P<skip>"..."|//...|/*...*/|import Foo|...)
        |
        (?P<ident>\b(JSONSubscriptType|JSONPromise|...|JSON|App|Tiger|...)\b)

    匹配逻辑：
        - 正则引擎从左到右扫描源码；
        - 命中 (?P<skip>...) 时，process_file 中的回调原样返回，
          于是该区域内部的同名标识符（如字符串里的 "App"）不会被改写；
        - 命中 (?P<ident>...) 时，按 mapping 查表替换。

    关键点：
        - 标识符按长度降序排列，让最长的标识符先尝试匹配（虽然
          \b 已能保证不跨词，但显式排序更稳妥），避免
          "JSONError" 被先匹配为 "JSON"。
        - 所有 key 已是合法 Swift 标识符，不存在正则元字符，
          故无需额外 re.escape，但出于稳健仍调用 re.escape。
        - 跳过区域优先于标识符匹配，是因为 Python 正则在 alternation
          中遵循 "leftmost-match"：在同一个起始位置，会按从左到右的
          顺序选择第一条能匹配的分支。当某位置以 `"` / `/` / `#` /
          `import` 开头时会先尝试 skip 分支并整段吃掉，从而确保
          其内部不会被进入标识符替换分支。
    """
    keys_sorted = sorted(mapping.keys(), key=len, reverse=True)
    alternation = "|".join(re.escape(k) for k in keys_sorted)
    # \b 在 ASCII 标识符之间能正确划分边界
    return re.compile(
        rf'(?P<skip>{_SKIP_REGION_PATTERN})|(?P<ident>\b(?:{alternation})\b)'
    )


# ------------------------------------------------------------
# 4. 文件遍历
# ------------------------------------------------------------

def iter_source_files(target_dirs: List[str]) -> List[str]:
    """
    递归收集所有需要被处理的源代码文件路径。

    跳过：
        - 不存在的根目录
        - SKIP_DIR_PARTS 中列出的目录段
        - 后缀不在 SOURCE_FILE_EXTS 中的文件
    """
    collected: List[str] = []

    for root_dir in target_dirs:
        if not os.path.isdir(root_dir):
            print(f"[提示] 目录不存在，已跳过: {root_dir}")
            continue

        for dirpath, dirnames, filenames in os.walk(root_dir):
            # 原地裁剪 dirnames，os.walk 会按修改后的列表继续递归
            dirnames[:] = [d for d in dirnames if d not in SKIP_DIR_PARTS]

            for fname in filenames:
                ext = os.path.splitext(fname)[1].lower()
                if ext not in SOURCE_FILE_EXTS:
                    continue
                collected.append(os.path.join(dirpath, fname))

    return collected


# ------------------------------------------------------------
# 5. 单文件替换
# ------------------------------------------------------------

# 字符串字面量定界符前缀检测：匹配开头任意数量的 # 后跟 "
# - 普通字符串 "..."        : hashes=""    => 插值前缀 "\("
# - Swift 多行 """ ... """ : hashes=""    => 插值前缀 "\("
# - 扩展定界 #"..."#        : hashes="#"   => 插值前缀 "\#("
# - 扩展定界 ##"..."##      : hashes="##"  => 插值前缀 "\##("
_STRING_DELIMITER_RE = re.compile(r'^(#*)"')


def process_file(
    path: str,
    pattern: re.Pattern,
    mapping: Dict[str, str],
    dry_run: bool,
) -> Tuple[int, Dict[str, int]]:
    """
    对单个文件执行替换。

    返回：(本文件总替换次数, {原类名: 命中次数} 计数)
    """
    per_key_hits: Dict[str, int] = {}

    # 文件读取：使用 utf-8 + 回退 latin-1 兜底，避免极少数二进制污染源码崩溃
    try:
        with open(path, "r", encoding="utf-8") as f:
            original = f.read()
    except UnicodeDecodeError:
        try:
            with open(path, "r", encoding="latin-1") as f:
                original = f.read()
        except Exception as e:                       # pragma: no cover
            print(f"[错误] 无法读取 {path}: {e}", file=sys.stderr)
            return 0, per_key_hits

    total_hits = 0

    # 仅对 Swift 文件启用字符串插值处理：
    #   .h / .m 等 Obj-C / C 文件没有 \(...) 字符串插值语法，整段字符串
    #   一律按字面量保留，避免误把 @"\(foo)" 当成代码处理。
    is_swift = os.path.splitext(path)[1].lower() == ".swift"

    def _replace_one_ident(old: str) -> str:
        """对单个标识符做替换，并累计计数。"""
        nonlocal total_hits
        total_hits += 1
        per_key_hits[old] = per_key_hits.get(old, 0) + 1
        # 一定能查到，因为 pattern 中 ident 分支的备选项来自 mapping.keys()
        return mapping[old]

    def _process_string_interpolation(s: str) -> str:
        # raw docstring：内含 \( 等转义序列
        r"""
        处理 Swift 字符串字面量中的 \(...) 插值。

        参数：
            s : 完整的字符串字面量（含定界符），来自 skip 分支的命中。

        返回：
            处理后的字符串：字面量字符保持不变，仅对每个插值
            \(expr) / \#(expr) / \##(expr) 中的 `expr` 部分递归
            交给同一套替换引擎（pattern.sub(_sub, expr)），从而
            支持任意嵌套（字符串中字符串、字符串中注释等）。

        实现要点：
            1. 通过 ^(#*)" 检测字符串定界符的 # 数量，决定插值前缀。
            2. 手写括号配对扫描定位 \(...) 的右括号；
               扫描期间遇到嵌套的双引号字符串 "..."，把它整段跳过
               （内部的括号和反斜杠转义都不应破坏外层括号配对）。
            3. 对找出的每段 expr 递归调用 pattern.sub(_sub, expr)，
               这样 expr 内部如果还有字符串/注释/标识符，都会被
               外层 _sub 用同一套规则正确处理。
        """
        m = _STRING_DELIMITER_RE.match(s)
        if not m:
            return s  # 理论上不会发生，防御性处理

        hashes = m.group(1)
        # 插值前缀字符串： '\' + N 个 '#' + '('
        interp_prefix = "\\" + hashes + "("
        prefix_len = len(interp_prefix)

        # 快速短路：字面量里没有插值前缀就直接返回，避免无谓扫描
        if interp_prefix not in s:
            return s

        out: List[str] = []
        i = 0
        n = len(s)

        while i < n:
            idx = s.find(interp_prefix, i)
            if idx < 0:
                # 后面没有插值，剩余字面量原样追加
                out.append(s[i:])
                break

            # ① 追加上一个插值结束点 ~ 当前 \( 之间的字面量（含 \(）
            out.append(s[i:idx + prefix_len])

            # ② 从 \( 后开始按括号深度扫描，找出匹配的 )
            j = idx + prefix_len
            depth = 1
            while j < n and depth > 0:
                c = s[j]
                if c == '"':
                    # 跳过表达式中的嵌套字符串字面量
                    # 只处理简单 "..." 形态：内部 \" 视作转义。
                    # 多层 #"..."# 在表达式里极罕见，这里不专门支持，
                    # 退而求其次：交给后续的 pattern.sub 在递归阶段处理。
                    j += 1
                    while j < n and s[j] != '"':
                        if s[j] == "\\" and j + 1 < n:
                            j += 2  # 跨过转义对（\" \\ \( 等）
                            continue
                        j += 1
                    j += 1  # 跨过右双引号
                elif c == "(":
                    depth += 1
                    j += 1
                elif c == ")":
                    depth -= 1
                    j += 1
                else:
                    j += 1

            # 走到这里：j-1 指向匹配的 )；表达式范围为 s[idx+prefix_len : j-1]
            expr_end = j - 1
            expr = s[idx + prefix_len:expr_end]

            # ③ 表达式部分递归走完整替换：内部的字符串/注释会再次进入
            #   _sub 的 skip 分支（其中字符串又会回到本函数），标识符
            #   则进入 _replace_one_ident。计数会被正确累计。
            new_expr = pattern.sub(_sub, expr)
            out.append(new_expr)
            out.append(")")

            i = j  # j 已跨过 )，下一轮从这里继续找下一个 \(

        return "".join(out)

    def _sub(m: re.Match) -> str:
        # raw docstring：含 \( 等转义序列
        r"""
        替换回调：

            - 命中"跳过区域"（字符串 / 注释 / import 行）时：
                * 注释 / import / 非 Swift 文件 → 整段原样返回；
                * Swift 字符串字面量 → 进入插值处理，仅替换 \(...) 内部。
            - 命中"待替换标识符"时：按 mapping 查表替换并累计计数。
        """
        skip_region = m.group("skip")
        if skip_region is not None:
            # 字符串字面量需要进一步处理 \(...) 插值；其它跳过区域直接返回。
            if is_swift and _STRING_DELIMITER_RE.match(skip_region):
                return _process_string_interpolation(skip_region)
            return skip_region

        # 普通标识符替换
        return _replace_one_ident(m.group("ident"))

    new_content = pattern.sub(_sub, original)

    if total_hits == 0 or new_content == original:
        return 0, per_key_hits

    if not dry_run:
        # ------------------------------------------------------------
        # 关键修复：CocoaPods 默认把 Pods/ 内的源文件权限设为只读
        # (-r--r--r--, mode 0o444)，直接 open(..., "w") 会抛
        # PermissionError，导致所有 Pods 库源码无法被写回。
        # 因此写入前先尝试为所有者补上 +w 位（0o200）。
        # ------------------------------------------------------------
        try:
            current_mode = os.stat(path).st_mode
            if not (current_mode & 0o200):
                os.chmod(path, current_mode | 0o200)
        except OSError as e:
            # chmod 失败也继续尝试写，open 会再报一次更明确的错误
            print(f"[警告] 解除只读失败 {path}: {e}", file=sys.stderr)

        try:
            with open(path, "w", encoding="utf-8") as f:
                f.write(new_content)
        except Exception as e:
            # 显眼地报错，并把失败信息回传给主流程汇总
            print(f"[错误] ✗ 写回失败 {path}: {e}")
            return -1, per_key_hits

    return total_hits, per_key_hits


# ------------------------------------------------------------
# 6. 主流程
# ------------------------------------------------------------

def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="对三方库 SwifterKnife / SwiftyTiger / SwiftyNetwork / "
                    "SwiftyIssued / SwiftyIAP 及主工程 AiryGallery 做类名德语化混淆。"
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="只统计将会发生的替换，不写回任何文件。",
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

    # ---- step 1. 加载并校验映射 ----
    try:
        mapping = load_rename_map(args.config)
    except Exception as e:
        print(f"[致命] 加载配置失败: {e}", file=sys.stderr)
        return 2

    if not mapping:
        print("[致命] 未读取到任何映射条目，请检查 YAML 配置。", file=sys.stderr)
        return 2

    try:
        validate_mapping(mapping)
    except ValueError as e:
        print(f"[致命] {e}", file=sys.stderr)
        return 2

    pattern = build_pattern(mapping)

    print(f"已加载 {len(mapping)} 条类名映射。")
    print(f"扫描根目录:")
    for d in TARGET_DIRS:
        marker = "✓" if os.path.isdir(d) else "✗（不存在）"
        print(f"  {marker} {d}")

    # ---- step 2. 收集文件 ----
    files = iter_source_files(TARGET_DIRS)
    print(f"将扫描 {len(files)} 个源文件 (.swift/.h/.m/.mm)。")

    if args.dry_run:
        print("\n*** DRY-RUN 模式：不会修改任何文件。***\n")
    elif not args.yes:
        confirm = input("继续执行替换？(yes/N): ").strip().lower()
        if confirm not in ("y", "yes"):
            print("已取消。")
            return 0

    # ---- step 3. 逐文件替换 ----
    total_files_changed = 0
    total_replacements = 0
    failed_files: List[str] = []                          # 写入失败的文件列表
    aggregated_hits: Dict[str, int] = {}

    for path in files:
        hits, per_key = process_file(path, pattern, mapping, args.dry_run)
        rel_path = os.path.relpath(path, PROJECT_ROOT)
        if hits == -1:
            # 写入失败（如只读权限拒绝），单独汇总
            failed_files.append(rel_path)
        elif hits > 0:
            total_files_changed += 1
            total_replacements += hits
            for k, v in per_key.items():
                aggregated_hits[k] = aggregated_hits.get(k, 0) + v
            print(f"  [{hits:>4} 处] {rel_path}")

    # ---- step 4. 汇总 ----
    print("\n========== 完成 ==========")
    print(f"修改文件数: {total_files_changed}")
    print(f"替换总次数: {total_replacements}")
    if failed_files:
        print(f"\n[严重] 写回失败 {len(failed_files)} 个文件：")
        for p in failed_files:
            print(f"   ✗ {p}")
        print("→ 这些文件未被修改，请检查权限/磁盘后重新执行本脚本。")

    if aggregated_hits:
        print("\n按类名命中次数 Top 30:")
        top = sorted(aggregated_hits.items(), key=lambda kv: kv[1], reverse=True)[:30]
        for old, n in top:
            print(f"  {old:35s} -> {mapping[old]:35s}  x {n}")

        unused = sorted(set(mapping.keys()) - set(aggregated_hits.keys()))
        if unused:
            print(f"\n以下 {len(unused)} 个映射在工程中未命中（可能是未使用的类型，可忽略）:")
            for k in unused:
                print(f"  - {k}")

    if args.dry_run:
        print("\n[DRY-RUN] 未写回任何文件。如需真正执行，请去掉 --dry-run。")
    else:
        print("\n请立刻执行：")
        print("  1) 在 Xcode 中 Clean Build Folder (Cmd+Shift+K) 并重新编译验证；")
        print("  2) 验证通过后立即 git commit Pods/ 与 AiryGallery/ 的改动；")
        print("  3) 不要再次 `pod install`，否则原始库源码会被覆盖回去。")
        print("\n如需回滚（德语类名 -> 原类名），请执行：")
        print("  python3 scripts/restore_classes.py")

    # 有写入失败时以非零码退出，CI / 用户都能立刻发现问题
    return 4 if failed_files else 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        print("\n已被用户中断。", file=sys.stderr)
        sys.exit(130)
