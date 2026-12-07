#!/usr/bin/env bash
# 发布前 PII 检查 —— 在 `moon publish` 之前必须跑，命中即阻断。
#
# 背景：moonmux 曾把作者联系方式发布到 mooncakes（0.2.0–0.9.1），
# mooncakes 不支持删除单个版本，代价是无法撤回。所以这个门禁必须严格。
#
# 用法：
#   bash scripts/check_pii.sh          # 检查当前工作树
#   bash scripts/check_pii.sh --strict # 同时检查 git 历史
#
# 退出码：0 = 干净；1 = 发现 PII（不要发布）

set -uo pipefail

STRICT=0
[ "${1:-}" = "--strict" ] && STRICT=1

FAIL=0
hit() {
  echo "  [HIT] $1"
  echo "        $2"
  FAIL=1
}

# 排除构建产物与本文件自身
# 注意：check_pii.sh 自身的检测规则里含有「身份证」「学号」等关键词与路径模式，
# 必须排除自身，否则会自匹配误报。
EXCLUDES=(--exclude-dir=_build --exclude-dir=.git --exclude-dir=target
          --exclude-dir=.mooncakes --exclude=check_pii.sh
          --exclude=pkg.generated.mbti)
FILES=(--include=*.mbt --include=*.md --include=*.py --include=*.yml
       --include=*.yaml --include=*.mod --include=*.pkg --include=*.json
       --include=*.toml --include=*.txt --include=*.sh)

echo "=== 1. 邮箱地址 ==="
# 允许 example.com / noreply.github.com / 工具链官方域名。
# 要求域名部分含已知 TLD，避免把 MoonBit 包引用（@pkgname.Type）误判为邮箱。
OUT=$(grep -rnE "[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.(com|cn|org|net|io|dev|edu|gov|co|me|info|xyz|top|cc)" . \
  "${EXCLUDES[@]}" "${FILES[@]}" 2>/dev/null \
  | grep -viE "example\.com|noreply\.github\.com|moonbitlang\.(com|cn)|@types|@babel|@vitejs" || true)
[ -n "$OUT" ] && hit "发现邮箱" "$OUT" || echo "  OK"

echo "=== 2. 手机号（中国大陆 11 位）==="
OUT=$(grep -rnE "(^|[^0-9])1[3-9][0-9]{9}([^0-9]|$)" . \
  "${EXCLUDES[@]}" "${FILES[@]}" 2>/dev/null || true)
[ -n "$OUT" ] && hit "发现手机号" "$OUT" || echo "  OK"

echo "=== 3. 微信号 / QQ 号 ==="
OUT=$(grep -rniE "wechat[_ ]?id|weixin[_ ]?id|微信号|qq[ _]?number|qq[：: ]*[0-9]{5,}" . \
  "${EXCLUDES[@]}" "${FILES[@]}" 2>/dev/null | grep -v "check_pii.sh" || true)
[ -n "$OUT" ] && hit "发现社交账号" "$OUT" || echo "  OK"

echo "=== 4. 身份证 / 银行卡（15-19 位连续数字）==="
OUT=$(grep -rnE "[0-9]{15,19}" . \
  "${EXCLUDES[@]}" "${FILES[@]}" 2>/dev/null \
  | grep -v "check_pii.sh" \
  | grep -vE "sha256|sha512|[0-9a-f]{32,}|0x[0-9a-f]+|version|20[0-9]{2}" || true)
[ -n "$OUT" ] && hit "发现长数字串（需人工确认）" "$OUT" || echo "  OK"

echo "=== 5. 真实姓名 / 学校 / 单位 ==="
# 用 \b 边界避免匹配本脚本自身的规则文本（脚本已 exclude，但 grep 仍会扫到本行）
OUT=$(grep -rnE "真实姓名|身份证号|学号|所在班级|指导教师|所在学校|工作单位|家庭住址" . \
  "${EXCLUDES[@]}" "${FILES[@]}" 2>/dev/null | grep -v "check_pii.sh" || true)
[ -n "$OUT" ] && hit "发现身份信息字段" "$OUT" || echo "  OK"

echo "=== 6. 本机绝对路径（会暴露用户名）==="
# 注意：Windows 路径用单引号 ERE（'C:\\Users\\' 匹配单个反斜杠）
OUT=$(grep -rnE 'C:\\Users\\|/c/Users/|/home/[a-z]+/|Desktop/moonbit' . \
  "${EXCLUDES[@]}" "${FILES[@]}" 2>/dev/null | grep -v "check_pii.sh" || true)
[ -n "$OUT" ] && hit "发现本机路径" "$OUT" || echo "  OK"

echo "=== 7. API token / 密钥 ==="
# 排除 GitHub Action 的 commit SHA（40 位 hex，形如 uses: xxx@<sha>）
OUT=$(grep -rnE "ghp_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{30,}" . \
  "${EXCLUDES[@]}" "${FILES[@]}" 2>/dev/null | grep -v "check_pii.sh" || true)
[ -n "$OUT" ] && hit "发现疑似 token" "$OUT" || echo "  OK"

echo "=== 8. git 提交身份 ==="
AUTHORS=$(git log --format="%an <%ae>" 2>/dev/null | sort -u || true)
BAD=$(echo "$AUTHORS" | grep -viE "noreply\.github\.com|example\.com|users\.noreply" || true)
if [ -n "$BAD" ]; then
  hit "提交作者含真实邮箱" "$BAD"
else
  echo "  OK"
  echo "$AUTHORS" | sed 's/^/        /'
fi

echo "=== 9. git 本地配置 ==="
CFG_EMAIL=$(git config --local user.email 2>/dev/null || echo "(未设置)")
case "$CFG_EMAIL" in
  *noreply.github.com|*example.com|"(未设置)")
    echo "  OK ($CFG_EMAIL)" ;;
  *)
    hit "本仓库 user.email 不是 noreply" "$CFG_EMAIL" ;;
esac

if [ "$STRICT" = "1" ]; then
  echo "=== 10. git 历史内容（--strict）==="
  # 只匹配含已知 TLD 的邮箱，避免把 MoonBit 包引用（@pkgname.Type）误判
  OUT=$(git log -p --all 2>/dev/null \
    | grep -oE "[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.(com|cn|org|net|io|dev|edu|gov|co|me|info|xyz|top|cc)" \
    | sort -u \
    | grep -viE "example\.com|noreply\.github\.com|moonbitlang" || true)
  [ -n "$OUT" ] && hit "历史提交内容含邮箱" "$OUT" || echo "  OK"
fi

echo
if [ "$FAIL" = "1" ]; then
  echo "❌ 发现 PII，禁止发布。请先清理后重跑。"
  exit 1
fi
echo "✅ PII 检查通过，可以发布。"
