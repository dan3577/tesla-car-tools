#!/bin/sh
# 在车机上以 root 执行：把 Car Tools 注册进应用菜单（web-apps 路径，无需 Qt 插件 / ptrace 注入）。
# 菜单只在 QtCar 启动时读取，因此重启会黑屏约 10 秒；停车状态下操作。
# 用法：sh register.sh [--no-restart]
# 前提：本仓库文件已上传到 /home/tesla/car-tools/，且 car-tools-api.sh 正通过 127.0.0.1:8800 提供 API。
set -eu
APP=/home/tesla/car-tools/webapp/tesla.cartools
TARGET=/usr/tesla/UI/assets/web-apps
DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)

# 图标在仓库中以 *.png.b64 文本保存（便于纯文本渠道分发）；首次运行/缺失时自动解码
for b in "$DIR"/*.png.b64 "$DIR"/webapp/tesla.cartools/*.png.b64; do
    [ -f "$b" ] || continue
    p="${b%.b64}"
    [ -f "$p" ] && continue
    if ! base64 -d "$b" > "$p" 2>/dev/null; then
        echo "[cartools] failed to decode $b (need base64)" >&2
        exit 1
    fi
done

if [ ! -f "$APP/webapp.json" ]; then
    echo "[cartools] missing $APP/webapp.json" >&2
    exit 1
fi

if ! grep -q " $TARGET " /proc/mounts; then
    # CarPlay 正常会挂载此目录；未挂载时先复制原厂内容到可写分支再 bind-mount，避免丢原厂图标
    S=/run/thirdparty/web-apps
    rm -rf "$S"; mkdir -p "$S"
    cp -a "$TARGET/." "$S/"
    mount --bind "$S" "$TARGET"
fi

rm -rf "$TARGET/tesla.cartools"
cp -a "$APP" "$TARGET/tesla.cartools"
chmod -R a+rX "$TARGET/tesla.cartools"
echo "[cartools] icon registered"

[ "${1:-}" = "--no-restart" ] && exit 0
sv restart /service/qtcar >/dev/null
sleep 10
pidof QtCar >/dev/null && echo "[cartools] the screen is back" || {
    echo "[cartools] QtCar did not come back" >&2
    exit 1
}
