#!/bin/bash
# Car Tools 本地 API 启动器（幂等 + 休眠唤醒自愈）
# Chromium 运行在独立 netns chromium-nointernet，只有 lo，访问不到主 netns 的 127.0.0.1。
# 主 netns 用 Unix socket 承载 API（保留主 netns 的 ss/iptables/sv 视图），
# chromium-nointernet netns 用 socat 把 127.0.0.1:8800 桥接到该 Unix socket。
# Unix socket 跨 netns 可见（/tmp 为共同挂载点），AF_UNIX 不受 netns 隔离。
# 车辆休眠唤醒后 netns 可能被重建（lo 被复位为 DOWN）或桥接进程丢失，App 会报「无法访问」；
# 这里每次都确保 lo UP，并用 1.5s HTTP 探测确认 127.0.0.1:8800 真正可用，失败就重建桥接/API。
API=/home/tesla/car-tools-api.sh
SOCK=/tmp/car-tools-api.sock
LOG=/home/tesla/car-tools-api.log
NS=chromium-nointernet

[ -f "$API" ] || exit 0
[ -x /usr/bin/socat ] || exit 0

start_api(){
  rm -f "$SOCK"
  setsid /usr/bin/socat "UNIX-LISTEN:$SOCK,fork,unlink-early" \
    EXEC:"/bin/bash $API" >>"$LOG" 2>&1 </dev/null &
  sleep 0.3
}

# 1) 主 netns：Unix socket API 服务（不存在则拉起）
if ! /sbin/ss -xl 2>/dev/null | grep -q "car-tools-api.sock"; then
  start_api
fi

# 2) chromium-nointernet netns：TCP 127.0.0.1:8800 -> Unix socket
if /sbin/ip netns list 2>/dev/null | grep -q "^$NS"; then
  # lo 必须是 UP，否则回环 127.0.0.1 不可用（休眠唤醒重建 netns 后常见）
  /sbin/ip netns exec "$NS" /sbin/ip link set lo up 2>/dev/null

  # 健康探测：1.5s 内拿到 index.html 才算正常（不依赖 /api/* 的 DV 读取）
  if ! /sbin/ip netns exec "$NS" /usr/bin/curl -fsS -m 1.5 -o /dev/null \
      "http://127.0.0.1:8800/index.html" 2>/dev/null; then
    # 清理 8800 上的残留监听（有端口无响应，多为桥接指向已失效的 socket）
    if /sbin/ip netns exec "$NS" /sbin/ss -lntp 2>/dev/null | grep -q ':8800 '; then
      for p in $(/sbin/ip netns exec "$NS" /sbin/ss -lntp 2>/dev/null \
          | grep ':8800 ' | grep -o 'pid=[0-9]*' | cut -d= -f2 | sort -u); do
        kill "$p" 2>/dev/null
      done
      sleep 0.3
    fi
    # API 的 Unix socket 不存在或残留则重建
    if ! /sbin/ss -xl 2>/dev/null | grep -q "car-tools-api.sock"; then
      start_api
    fi
    /sbin/ip netns exec "$NS" setsid /usr/bin/socat \
      TCP-LISTEN:8800,bind=127.0.0.1,reuseaddr,fork \
      "UNIX-CONNECT:$SOCK" >>"$LOG" 2>&1 </dev/null &
  fi
fi
exit 0
