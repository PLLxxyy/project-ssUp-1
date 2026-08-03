#!/usr/bin/env bash
# 双副本部署回归脚本（可重复执行）
#
# 完整流程：
#   1. 构建前后端镜像
#   2. 同机同时启动两个独立副本（不同项目名、不同端口、不同卷/网络）
#   3. 两副本存活/就绪探针均须 200
#   4. 严格初始化数据（禁止容错，断言退出码与输出）
#   5. 断言数据卷隔离：在副本A写入独有数据，副本B不可见，反之亦然
#   6. 断言幂等：二次 seed 不重复建数据、不清空考试记录/错题本
#   7. 清理（无论成功失败）
#
# 退出码：0 全部通过；非 0 存在失败。
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
cd "${ROOT_DIR}"

PROJECT_A="${PROJECT_A:-exam-reg-a}"
PROJECT_B="${PROJECT_B:-exam-reg-b}"
PORT_BASE="${PORT_BASE:-31000}"

PASS_COUNT=0
FAIL_COUNT=0

log()  { printf '\033[0;36m[INFO]\033[0m %s\n' "$*"; }
ok()   { printf '\033[0;32m[PASS]\033[0m %s\n' "$*"; PASS_COUNT=$((PASS_COUNT+1)); }
fail() { printf '\033[0;31m[FAIL]\033[0m %s\n' "$*" >&2; FAIL_COUNT=$((FAIL_COUNT+1)); }
die()  { fail "$*"; exit 1; }

# 在 [PORT_BASE, PORT_BASE+200) 区间内寻找 8 个连续空闲端口
find_free_ports() {
  local start="$PORT_BASE"
  local end=$((start + 200))
  local p=$start
  while [ $p -lt $end ]; do
    local all_free=1
    local candidate=()
    for i in 0 1 2 3 4 5 6 7; do
      local port=$((p + i))
      if nc -z 127.0.0.1 "$port" 2>/dev/null; then
        all_free=0
        p=$((port + 1))
        break
      fi
      candidate+=("$port")
    done
    if [ "$all_free" -eq 1 ]; then
      echo "${candidate[0]} ${candidate[1]} ${candidate[2]} ${candidate[3]} ${candidate[4]} ${candidate[5]} ${candidate[6]} ${candidate[7]}"
      return 0
    fi
  done
  return 1
}

# 等待某 URL 返回指定 HTTP 状态码
wait_for_http() {
  local url="$1" expected="$2" timeout="${3:-90}" label="${4:-$url}"
  local deadline=$((SECONDS + timeout))
  while [ "$SECONDS" -lt "$deadline" ]; do
    local code
    code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 3 "$url" 2>/dev/null || echo 000)
    if [ "$code" = "$expected" ]; then
      return 0
    fi
    sleep 2
  done
  fail "${label} 在 ${timeout}s 内未返回 ${expected}（最后状态: ${code:-000}）"
  return 1
}

# 执行某副本的 compose 命令
compose_a() { docker compose -p "$PROJECT_A" "$@"; }
compose_b() { docker compose -p "$PROJECT_B" "$@"; }

# 启动某副本
start_instance() {
  local proj="$1" fe="$2" be="$3" mo="$4" rd="$5"
  log "启动副本 ${proj}（前端 ${fe} / 后端 ${be} / Mongo ${mo} / Redis ${rd}）"
  FRONTEND_PORT="$fe" BACKEND_PORT="$be" MONGODB_PORT="$mo" REDIS_PORT="$rd" \
  CORS_ORIGIN="http://localhost:${fe}" \
    docker compose -p "$proj" up -d
}

# 预创建带显式子网的网络，规避主机默认地址池耗尽问题
# 需带上 compose 标签，使 compose 将其识别为自身管理的网络
ensure_network() {
  local proj="$1" subnet="$2"
  local net="${proj}_exam-network"
  if ! docker network inspect "$net" >/dev/null 2>&1; then
    docker network create --driver bridge --subnet "$subnet" \
      --label "com.docker.compose.network=exam-network" \
      --label "com.docker.compose.project=${proj}" \
      "$net" >/dev/null
  fi
}

# 在某副本后端容器内执行 seed:prod，严格校验
seed_strict() {
  local proj="$1" label="$2"
  log "初始化 ${label} 数据（严格模式）"
  local output rc
  set +e
  output=$(docker compose -p "$proj" exec -T backend npm run seed:prod 2>&1)
  rc=$?
  set -e
  if [ "$rc" -ne 0 ]; then
    echo "$output" >&2
    fail "${label} seed 退出码非 0: ${rc}"
    return 1
  fi
  echo "$output"
  if ! grep -q '幂等初始化完成' <<<"$output"; then
    fail "${label} seed 输出缺少 '幂等初始化完成' 标记"
    return 1
  fi
  local users questions exams
  users=$(grep -oE '用户: [0-9]+' <<<"$output" | grep -oE '[0-9]+' | head -1)
  questions=$(grep -oE '题目: [0-9]+' <<<"$output" | grep -oE '[0-9]+' | head -1)
  exams=$(grep -oE '考试: [0-9]+' <<<"$output" | grep -oE '[0-9]+' | head -1)
  [ "${users:-0}" -ge 2 ] || { fail "${label} seed 用户数异常: ${users}"; return 1; }
  [ "${questions:-0}" -ge 20 ] || { fail "${label} seed 题目数异常: ${questions}"; return 1; }
  [ "${exams:-0}" -ge 1 ] || { fail "${label} seed 考试数异常: ${exams}"; return 1; }
  ok "${label} seed 成功（用户=${users} 题目=${questions} 考试=${exams}）"
}

# 通过 mongosh 在某副本查询
mongo_count() {
  local proj="$1" query="$2"
  docker compose -p "$proj" exec -T mongodb mongosh --quiet \
    -u admin -p admin123 --authenticationDatabase admin exam_system \
    --eval "printjson(${query})" 2>/dev/null | tr -d '\r'
}

cleanup() {
  local rc=$?
  log "清理测试副本..."
  docker compose -p "$PROJECT_A" down -v >/dev/null 2>&1 || true
  docker compose -p "$PROJECT_B" down -v >/dev/null 2>&1 || true
  docker network rm "${PROJECT_A}_exam-network" >/dev/null 2>&1 || true
  docker network rm "${PROJECT_B}_exam-network" >/dev/null 2>&1 || true
  if [ "$rc" -eq 0 ] && [ "$FAIL_COUNT" -eq 0 ]; then
    log "清理完成"
  fi
}
trap cleanup EXIT

# ---------- 前置检查 ----------
command -v docker >/dev/null || die "未找到 docker"
docker info >/dev/null 2>&1 || die "Docker daemon 未运行"
command -v nc >/dev/null || die "未找到 nc (netcat)"
command -v curl >/dev/null || die "未找到 curl"

# ---------- 1. 端口分配与清理 ----------
log "分配测试端口..."
read -r FA BA MA RA FB BB MB RB <<<"$(find_free_ports)" \
  || die "无法在 ${PORT_BASE}-$((PORT_BASE+200)) 找到 8 个连续空闲端口"
log "副本A: 前端 ${FA} 后端 ${BA} Mongo ${MA} Redis ${RA}"
log "副本B: 前端 ${FB} 后端 ${BB} Mongo ${MB} Redis ${RB}"

log "清理可能残留的同名测试副本（含卷）..."
docker compose -p "$PROJECT_A" down -v >/dev/null 2>&1 || true
docker compose -p "$PROJECT_B" down -v >/dev/null 2>&1 || true

# ---------- 2. 构建镜像 ----------
log "构建前后端镜像..."
docker compose build

# ---------- 3. 启动两个副本 ----------
SUBNET_A="${SUBNET_A:-10.250.0.0/24}"
SUBNET_B="${SUBNET_B:-10.250.1.0/24}"
log "预创建独立网络（A=${SUBNET_A} B=${SUBNET_B}）"
ensure_network "$PROJECT_A" "$SUBNET_A"
ensure_network "$PROJECT_B" "$SUBNET_B"

start_instance "$PROJECT_A" "$FA" "$BA" "$MA" "$RA"
start_instance "$PROJECT_B" "$FB" "$BB" "$MB" "$RB"

# ---------- 4. 就绪检查（均须 200）----------
log "等待两副本就绪..."
wait_for_http "http://localhost:${BA}/api/health/live"  200 90 "副本A 存活探针"
wait_for_http "http://localhost:${BA}/api/health/ready" 200 90 "副本A 就绪探针"
wait_for_http "http://localhost:${BB}/api/health/live"  200 90 "副本B 存活探针"
wait_for_http "http://localhost:${BB}/api/health/ready" 200 90 "副本B 就绪探针"
wait_for_http "http://localhost:${FA}/"                 200 60 "副本A 前端首页"
wait_for_http "http://localhost:${FB}/"                 200 60 "副本B 前端首页"

# 就绪体必须包含 mongodb/redis 均 up
for label_port in "A:${BA}" "B:${BB}"; do
  label="${label_port%%:*}"; port="${label_port##*:}"
  body=$(curl -fsS "http://localhost:${port}/api/health/ready")
  echo "$body" | grep -q '"mongodb":{"status":"up"' || die "副本${label} MongoDB 未就绪: $body"
  echo "$body" | grep -q '"redis":{"status":"up"'   || die "副本${label} Redis 未就绪: $body"
  ok "副本${label} 就绪探针 200 且 MongoDB/Redis 均 up"
done

# 前端 /api 代理须可达后端
wait_for_http "http://localhost:${FA}/api/health/ready/" 200 30 "副本A 前端API代理"
wait_for_http "http://localhost:${FB}/api/health/ready/" 200 30 "副本B 前端API代理"

# ---------- 5. 严格初始化数据 ----------
seed_strict "$PROJECT_A" "副本A"
seed_strict "$PROJECT_B" "副本B"

# 初始化后两副本题目数应一致（各 20）
QA_AFTER_SEED=$(mongo_count "$PROJECT_A" 'db.questions.countDocuments({})')
QB_AFTER_SEED=$(mongo_count "$PROJECT_B" 'db.questions.countDocuments({})')
[ "$QA_AFTER_SEED" = "$QB_AFTER_SEED" ] && [ "$QA_AFTER_SEED" -ge 20 ] \
  && ok "初始化后两副本题目数一致（各 ${QA_AFTER_SEED}）" \
  || die "初始化后题目数不一致: A=${QA_AFTER_SEED} B=${QB_AFTER_SEED}"

# ---------- 6. 数据隔离断言 ----------
log "断言数据卷隔离..."

# 6.1 在 A 写入独有题目
MARKER_A="REG-A-$(date +%s)-$RANDOM"
TOKEN_A=$(curl -fsS -X POST "http://localhost:${BA}/api/auth/login" \
  -H 'Content-Type: application/json' \
  -d '{"email":"teacher@example.com","password":"teacher123456"}' \
  | python3 -c 'import sys,json;print(json.load(sys.stdin)["token"])')
CREATE_A=$(curl -fsS -X POST "http://localhost:${BA}/api/questions" \
  -H 'Content-Type: application/json' -H "Authorization: Bearer ${TOKEN_A}" \
  -d "{\"type\":\"single\",\"subject\":\"reg\",\"knowledgePoints\":[\"iso\"],\"difficulty\":\"easy\",\"score\":1,\"content\":\"${MARKER_A}\",\"options\":[{\"key\":\"A\",\"content\":\"A\",\"isCorrect\":true}],\"answer\":\"A\",\"explanation\":\"iso\"}")
echo "$CREATE_A" | grep -q '"success":true' || die "副本A 创建隔离题目失败: $CREATE_A"

# 6.2 在 B 写入独有题目
MARKER_B="REG-B-$(date +%s)-$RANDOM"
TOKEN_B=$(curl -fsS -X POST "http://localhost:${BB}/api/auth/login" \
  -H 'Content-Type: application/json' \
  -d '{"email":"teacher@example.com","password":"teacher123456"}' \
  | python3 -c 'import sys,json;print(json.load(sys.stdin)["token"])')
CREATE_B=$(curl -fsS -X POST "http://localhost:${BB}/api/questions" \
  -H 'Content-Type: application/json' -H "Authorization: Bearer ${TOKEN_B}" \
  -d "{\"type\":\"single\",\"subject\":\"reg\",\"knowledgePoints\":[\"iso\"],\"difficulty\":\"easy\",\"score\":1,\"content\":\"${MARKER_B}\",\"options\":[{\"key\":\"A\",\"content\":\"A\",\"isCorrect\":true}],\"answer\":\"A\",\"explanation\":\"iso\"}")
echo "$CREATE_B" | grep -q '"success":true' || die "副本B 创建隔离题目失败: $CREATE_B"

# 6.3 通过直连 MongoDB 断言隔离
CA=$(mongo_count "$PROJECT_A" "db.questions.countDocuments({content:/${MARKER_A}/})")
CB_IN_A=$(mongo_count "$PROJECT_A" "db.questions.countDocuments({content:/${MARKER_B}/})")
CB=$(mongo_count "$PROJECT_B" "db.questions.countDocuments({content:/${MARKER_B}/})")
CA_IN_B=$(mongo_count "$PROJECT_B" "db.questions.countDocuments({content:/${MARKER_A}/})")

[ "$CA" = "1" ]      || die "副本A 应含 A 标记题目，实际 ${CA}"
[ "$CB_IN_A" = "0" ] || die "副本A 不应含 B 标记题目，实际 ${CB_IN_A}"
[ "$CB" = "1" ]      || die "副本B 应含 B 标记题目，实际 ${CB}"
[ "$CA_IN_B" = "0" ] || die "副本B 不应含 A 标记题目，实际 ${CA_IN_B}"
ok "MongoDB 数据隔离：A 有 A 标记(${CA})、无 B 标记(${CB_IN_A})；B 有 B 标记(${CB})、无 A 标记(${CA_IN_B})"

# 6.4 通过 API 总数断言（A 与 B 各比 seed 后多 1）
QA_NOW=$(mongo_count "$PROJECT_A" 'db.questions.countDocuments({})')
QB_NOW=$(mongo_count "$PROJECT_B" 'db.questions.countDocuments({})')
[ "$QA_NOW" -eq "$((QA_AFTER_SEED + 1))" ] || die "副本A 题目数应为 $((QA_AFTER_SEED+1))，实际 ${QA_NOW}"
[ "$QB_NOW" -eq "$((QB_AFTER_SEED + 1))" ] || die "副本B 题目数应为 $((QB_AFTER_SEED+1))，实际 ${QB_NOW}"
ok "题目总数隔离：A=${QA_NOW} B=${QB_NOW}（互不影响）"

# 6.5 Redis 隔离：同名 key 写不同值
docker compose -p "$PROJECT_A" exec -T redis redis-cli SET reg_marker "value-A" EX 60 >/dev/null
docker compose -p "$PROJECT_B" exec -T redis redis-cli SET reg_marker "value-B" EX 60 >/dev/null
RA_VAL=$(docker compose -p "$PROJECT_A" exec -T redis redis-cli GET reg_marker | tr -d '\r')
RB_VAL=$(docker compose -p "$PROJECT_B" exec -T redis redis-cli GET reg_marker | tr -d '\r')
[ "$RA_VAL" = "value-A" ] || die "副本A Redis 值异常: ${RA_VAL}"
[ "$RB_VAL" = "value-B" ] || die "副本B Redis 值异常: ${RB_VAL}"
ok "Redis 数据隔离：同名 key reg_marker 在 A=${RA_VAL}、B=${RB_VAL}"

# 6.6 卷/网络命名隔离
docker volume ls --format '{{.Name}}' | grep -q "^${PROJECT_A}_mongodb_data$" \
  || die "未找到卷 ${PROJECT_A}_mongodb_data"
docker volume ls --format '{{.Name}}' | grep -q "^${PROJECT_B}_mongodb_data$" \
  || die "未找到卷 ${PROJECT_B}_mongodb_data"
docker network ls --format '{{.Name}}' | grep -q "^${PROJECT_A}_exam-network$" \
  || die "未找到网络 ${PROJECT_A}_exam-network"
docker network ls --format '{{.Name}}' | grep -q "^${PROJECT_B}_exam-network$" \
  || die "未找到网络 ${PROJECT_B}_exam-network"
ok "卷与网络按项目名独立：${PROJECT_A}_* / ${PROJECT_B}_*"

# ---------- 7. 幂等断言：二次 seed 不重复建、不清空业务数据 ----------
log "断言 seed 幂等性..."
# 先在副本A 插入哨兵考试记录与错题本，验证 seed 不清空
SENTINEL_STUDENT=$(mongo_count "$PROJECT_A" 'db.users.findOne({role:"student"})')
# 用 mongosh 直接插入一条考试记录与错题本作为哨兵
docker compose -p "$PROJECT_A" exec -T mongodb mongosh --quiet \
  -u admin -p admin123 --authenticationDatabase admin exam_system --eval '
  const sid = db.users.findOne({role:"student"})._id;
  const eid = db.exams.findOne()._id;
  db.examrecords.insertOne({examId:eid, studentId:sid, answers:[], totalScore:100, obtainedScore:77, status:"graded", submittedAt:new Date()});
  db.wrongquestions.insertOne({studentId:sid, questionId:db.questions.findOne()._id, userAnswer:"sentinel-answer"});
  ' >/dev/null 2>&1
RECORDS_BEFORE=$(mongo_count "$PROJECT_A" 'db.examrecords.countDocuments({obtainedScore:77,totalScore:100})')
WRONG_BEFORE=$(mongo_count "$PROJECT_A" 'db.wrongquestions.countDocuments({userAnswer:"sentinel-answer"})')
[ "$RECORDS_BEFORE" = "1" ] || die "哨兵考试记录插入失败: ${RECORDS_BEFORE}"
[ "$WRONG_BEFORE" = "1" ]  || die "哨兵错题本插入失败: ${WRONG_BEFORE}"

# 二次 seed
seed_strict "$PROJECT_A" "副本A(二次幂等)"

# 题目数不应增长
QA_AFTER_2ND=$(mongo_count "$PROJECT_A" 'db.questions.countDocuments({})')
[ "$QA_AFTER_2ND" = "$QA_NOW" ] || die "二次 seed 后题目数增长: ${QA_NOW} -> ${QA_AFTER_2ND}"
ok "二次 seed 后题目数不变（${QA_AFTER_2ND}）"

# 哨兵考试记录/错题本仍在
RECORDS_AFTER=$(mongo_count "$PROJECT_A" 'db.examrecords.countDocuments({obtainedScore:77,totalScore:100})')
WRONG_AFTER=$(mongo_count "$PROJECT_A" 'db.wrongquestions.countDocuments({userAnswer:"sentinel-answer"})')
[ "$RECORDS_AFTER" = "1" ] || die "二次 seed 清空了考试记录: ${RECORDS_AFTER}"
[ "$WRONG_AFTER" = "1" ]  || die "二次 seed 清空了错题本: ${WRONG_AFTER}"
ok "二次 seed 未清空考试记录(${RECORDS_AFTER})与错题本(${WRONG_AFTER})"

# ---------- 结果汇总 ----------
echo ""
echo "============================================================"
if [ "$FAIL_COUNT" -eq 0 ]; then
  printf '\033[0;32m双副本部署回归全部通过（%d 项断言）\033[0m\n' "$PASS_COUNT"
  echo "  副本A: http://localhost:${FA}  (后端 :${BA})"
  echo "  副本B: http://localhost:${FB}  (后端 :${BB})"
  echo "============================================================"
  exit 0
else
  printf '\033[0;31m双副本部署回归存在失败：%d 通过 / %d 失败\033[0m\n' "$PASS_COUNT" "$FAIL_COUNT"
  echo "============================================================"
  exit 1
fi
