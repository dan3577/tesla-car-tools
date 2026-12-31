#!/bin/bash
# Car Tools 本地 API 启动器（幂等）
# Chromium 运行在独立 netns chromium-nointernet，只有 lo，访问不到主 netns 的 127.0.0.1。
# 主 netns 用 Unix socket 承载 API（保留主 netns 的 ss/iptables/sv 视图），
# chromium-nointernet netns 用 socat 把 127.0.0.1:8800 桥接到该 Unix socket。
# Unix socket 跨 netns 可见（/tmp 为共同挂载点），AF_UNIX 不受 netns 隔离。
API=/home/tesla/car-tools-api.sh
SOCK=/tmp/car-tools-api.sock
LOG=/home/tesla/car-tools-api.log

[ -f "$API" ] || exit 0
[ -x /usr/bin/socat ] || exit 0

if ! /sbin/ss -xl 2>/dev/null | grep -q "car-tools-api.sock"; then
  rm -f "$SOCK"
  setsid /usr/bin/socat "UNIX-LISTEN:$SOCK,fork,unlink-early" \
    EXEC:"/bin/bash $API" >>"$LOG" 2>&1 </dev/null &
fi

if /sbin/ip netns list 2>/dev/null | grep -q '^chromium-nointernet'; then
  if ! /sbin/ip netns exec chromium-nointernet /sbin/ss -lnt 2>/dev/null | grep -q ':8800 '; then
    /sbin/ip netns exec chromium-nointernet setsid /usr/bin/socat \
      TCP-LISTEN:8800,bind=127.0.0.1,reuseaddr,fork \
      "UNIX-CONNECT:$SOCK" >>"$LOG" 2>&1 </dev/null &
  fi
fi
exit 0
