#!/bin/bash
# ==== Car Tools 车机本地 API（bash + socat，无 Python 依赖） ====
# 只监听 127.0.0.1:8800，由 socat 每个连接 fork 执行一次本脚本。
# 启动（/home 为 noexec，必须通过 /bin/bash 调用）：
#   setsid socat TCP-LISTEN:8800,bind=127.0.0.1,reuseaddr,fork \
#     EXEC:'/bin/bash /home/tesla/car-tools-api.sh' >/home/tesla/car-tools-api.log 2>&1 </dev/null &
# 前端：/home/tesla/car-tools/index.html
# 补丁组后端：/home/tesla/apply_realcar_grouped.sh

# socat EXEC 启动时 PATH 可能不含 /sbin（ss 会找不到，导致状态误报 false）
export PATH="/sbin:/usr/sbin:/usr/bin:/bin:$PATH"
BASE=/home/tesla
UI_FILE=$BASE/car-tools/index.html
STATE_FILE=$BASE/car-tools-state.json
PATCH_STATE=$BASE/car-tools-patches.txt
GROUPED=$BASE/apply_realcar_grouped.sh
VNC_SH=$BASE/vnc_bind_lan.sh
SSH_SH=$BASE/restore_2222.sh
USS_INJECT_SH=$BASE/uss_inject_start.sh
USS_STATE=$BASE/car-tools-ussinject.state
USS_ASSET=/usr/tesla/UI/assets/ap_visualization.zip
LOG_FILE=$BASE/car-tools-api.log
PATCH_GROUPS="theater allgear webcam otahide vent intro smartsummon norestart autoshift"
GROK_DVS="FEATURE_enableGrokForcedOverride FEATURE_enableGrokEarlyAccess GUI_featureGrokEnabled"
CAM_DVS="GUI_mobileCameraAccessEnabled GUI_mobileAccessEnabled FEATURE_CamViewerServiceEnabled GUI_CamViewerServiceEnabled"
USS_KEYS="frontLeft frontLeftMiddle frontMiddle frontRightMiddle frontRight rearLeft rearLeftMiddle rearMiddle rearRightMiddle rearRight"

alist(){ echo "$1"; }
jesc(){ printf '%s' "$1" | tr '\n\r' '  ' | sed 's/\\/\\\\/g; s/"/\\"/g'; }
now(){ date '+%F %T'; }
alog(){ echo "[$(now)] $*" >> "$LOG_FILE"; }
TMO_BIN=""
command -v timeout >/dev/null 2>&1 && TMO_BIN="timeout 0.6"
# 带超时执行命令；退出码 124 表示超时（休眠唤醒瞬间 DV 总线可能无响应，避免接口卡死）
bounded(){
    if [ -n "$TMO_BIN" ]; then
        $TMO_BIN "$@"
        return $?
    fi
    local tmp="/tmp/.ctdv.$$.$RANDOM" pid n=0
    "$@" >"$tmp" 2>/dev/null &
    pid=$!
    while kill -0 "$pid" 2>/dev/null; do
        n=$((n+1))
        if [ "$n" -ge 12 ]; then
            kill -9 "$pid" 2>/dev/null; wait "$pid" 2>/dev/null
            rm -f "$tmp"; return 124
        fi
        sleep 0.05
    done
    wait "$pid" 2>/dev/null; local rc=$?
    cat "$tmp" 2>/dev/null; rm -f "$tmp"
    return $rc
}
local_dv(){
    local out
    out=$(bounded /usr/local/bin/get-local-dv CenterDisplay "$1") || return $?
    printf '%s\n' "$out" | sed -n "s/^.*'\([^']*\)'.*$/\1/p" | head -1
}
json_num(){ case "$1" in ''|*[!0-9.]*) printf 'null';; *) printf '%s' "$1";; esac; }
ldv_field(){ printf '%s\n' "$1" | grep -m1 "^$2," | cut -d, -f2-; }

reply_json(){
    local body="$1" n
    n=$(printf '%s' "$body" | wc -c)
    printf 'HTTP/1.1 200 OK\r\nContent-Type: application/json; charset=utf-8\r\nContent-Length: %d\r\nConnection: close\r\nCache-Control: no-store\r\n\r\n%s' "$n" "$body"
}
reply_html(){
    if [ ! -f "$UI_FILE" ]; then
        reply_json '{"ok":false,"err":"index.html not deployed"}'; return
    fi
    local n
    n=$(wc -c < "$UI_FILE")
    printf 'HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: %d\r\nConnection: close\r\nCache-Control: no-store\r\n\r\n' "$n"
    cat "$UI_FILE"
}
reply_log(){
    local body lines esc
    lines=$(tail -n 40 "$LOG_FILE" 2>/dev/null | sed 's/\\/\\\\/g; s/"/\\"/g' | awk '{printf "%s\\n", $0}')
    esc=$(printf '%s' "$lines" | sed 's/\\n$//')
    body="{\"ok\":true,\"lines\":\"$esc\"}"
    reply_json "$body"
}

json_bool(){ [ "$1" = "true" ] && printf 'true' || printf 'false'; }

status_json(){
    local ssh_ok vnc_ok grok_ok allplay_ok qtcar_ok patch_mount pw cur pg p v pjson ussinject_ok
    /sbin/ss -lnt 2>/dev/null | grep -q ':2222 ' && ssh_ok=true || ssh_ok=false
    /sbin/ss -lnt 2>/dev/null | grep -q ':5900 ' && vnc_ok=true || vnc_ok=false
    ussinject_ok=false
    if grep -q " $USS_ASSET " /proc/mounts 2>/dev/null && /sbin/ss -lnt 2>/dev/null | grep -q ':18801 '; then
        ussinject_ok=true
    fi
    grok_ok=true
    for dv in $GROK_DVS; do
        bounded /usr/local/bin/ldvs 2>/dev/null | grep -qE "^${dv},true$" || grok_ok=false
    done
    /bin/pgrep -x allplay-rootd >/dev/null 2>&1 || /bin/pgrep -x carplay-allplay >/dev/null 2>&1 && allplay_ok=true || allplay_ok=false
    /bin/pgrep -x QtCar >/dev/null 2>&1 && qtcar_ok=true || qtcar_ok=false
    p=0
    for lib in /usr/tesla/UI/lib/libQtCarGUI.so.1.0.0 /usr/tesla/UI/lib/libQtCarVAPI.so.1.0.0 /usr/tesla/UI/bin/QtCarServer /usr/tesla/UI/lib/libQtCarUtils.so.1.0.0; do
        grep -q " $lib " /proc/mounts && p=$((p + 1))
    done
    if [ "$p" -ge 4 ]; then patch_mount=mounted
    elif [ "$p" -gt 0 ]; then patch_mount=partial
    else patch_mount=unmounted; fi
    pw=$(grep '^PASS=' "$VNC_SH" 2>/dev/null | head -1 | sed -n 's/^PASS="\${VNC_PASS:-\([^}]*\)}".*/\1/p')
    [ -f /tmp/dashcam/remote_dashcam_enabled ] && dash_ok=true || dash_ok=false
    cur=$(tr '\n' ' ' < "$PATCH_STATE" 2>/dev/null)
    pjson='{'
    for pg in $PATCH_GROUPS; do
        if [ "$p" -ge 4 ]; then
            case " $cur " in *" $pg "*) v=true;; *) v=false;; esac
        else
            v=false
        fi
        pjson="${pjson}\"${pg}\":$(json_bool "$v"),"
    done
    pjson="${pjson%,}}"
    printf '{"ok":true,"ssh":%s,"vnc":%s,"grok":%s,"livesentry":%s,"dashcamunlock":%s,"ussInject":%s,"vncPass":"%s","patchMount":"%s","patches":%s,"allplay":%s,"qtcar":%s,"time":"%s"}' \
        "$(json_bool "$ssh_ok")" "$(json_bool "$vnc_ok")" "$(json_bool "$grok_ok")" \
        "$(json_bool "$dash_ok")" "$(json_bool "$dash_ok")" "$(json_bool "$ussinject_ok")" \
        "$(jesc "$pw")" "$patch_mount" "$pjson" \
        "$(json_bool "$allplay_ok")" "$(json_bool "$qtcar_ok")" "$(now)"
}

# 只读 10 路 USS 逐探头厘米值（com.tesla.CenterDisplay /LocalDataValue），
# 与 GUI_useVisionParkAssist 纯视觉 3D 并存；不改任何 .so / DV 生产链路
uss_json(){
    local LD="" ALL="" k raw v ust vis front back vstat gear active mode stalled rc
    LD=$(bounded /usr/local/bin/ldvs 2>/dev/null)
    # 直接跟随原厂 10 路 PARK_USS_*：有效值返回原值，无数据返回 null（前端/车模自动隐藏）
    # 休眠时期 DV 无响应：首个探头 0.6s 超时后剩余探针直接返回 null，不让 HTTP 请求卡住
    stalled=0
    for k in $USS_KEYS; do
        if [ "$stalled" = "0" ]; then
            raw=$(local_dv "PARK_USS_$k"); rc=$?
            if [ "$rc" = "124" ]; then stalled=1; raw=""; fi
        else
            raw=""
        fi
        case "$raw" in ''|'<invalid>'|*[!0-9.]*) v=null;; *) v="$raw";; esac
        ALL="${ALL}\"${k}\":$v,"
    done
    ALL="${ALL%,}"
    if [ "$stalled" = "0" ]; then
        ust=$(local_dv PARK_USS_status); rc=$?
        [ "$rc" = "124" ] && ust=""
    else
        ust=""
    fi
    [ -n "$ust" ] || ust=Unknown
    vis=$(ldv_field "$LD" GUI_useVisionParkAssist)
    front=$(ldv_field "$LD" PARK_AP_RUBBERBAND_front)
    back=$(ldv_field "$LD" PARK_AP_RUBBERBAND_back)
    vstat=$(ldv_field "$LD" PARK_AP_RUBBERBAND_status)
    gear=$(ldv_field "$LD" VAPI_shiftState)
    active=$(ldv_field "$LD" GUI_parkAssistActive)
    [ "$vis" = "true" ] && mode=vision || mode=uss
    printf '{"ok":true,"uss":{%s},"ussStatus":"%s","mode":"%s","visionFront":%s,"visionBack":%s,"visionStatus":%s,"parkActive":%s,"gear":"%s","time":"%s"}' \
        "$ALL" "$(jesc "$ust")" "$mode" "$(json_num "$front")" "$(json_num "$back")" \
        "$(json_num "$vstat")" "$(json_bool "$active")" "$(jesc "$gear")" "$(now)"
}

set_uss_mode(){
    local vision="$1"
    case "$vision" in true|false) ;; *) printf '{"ok":false,"msg":"vision 须为 true/false"}'; return;; esac
    /usr/local/bin/sdv GUI_useVisionParkAssist "$vision" >/dev/null 2>&1
    printf '{"ok":true,"msg":"泊车显示源已切到 %s","uss":%s}' \
        "$([ "$vision" = true ] && echo '纯视觉 3D（USS 十路仍实时）' || echo '超声波十格弧')" "$(uss_json)"
}

switch_service(){
    local id="$1" on="$2" ok=true msg=''
    case "$id" in
        ssh)
            if [ "$on" = true ]; then
                out=$(sh "$SSH_SH" 2>&1); rc=$?
                [ "$rc" = 0 ] && msg="SSH 2222 已恢复（0.0.0.0:2222 + iptables 放行）" || { ok=false; msg="$out"; }
            else
                for pid in $(/bin/pgrep -f '/home/tesla/.ssh/sshd_tesla.conf' 2>/dev/null); do kill "$pid" 2>/dev/null; done
                /usr/sbin/iptables -D INPUT -s 192.168.0.0/24 -d 192.168.0.2/32 -p tcp --dport 2222 -j ACCEPT 2>/dev/null || true
                /usr/sbin/iptables -D INPUT -s 192.168.0.3/32 -p tcp --dport 2222 -j ACCEPT 2>/dev/null || true
                msg='已停止 sshd_tesla（2222）'
            fi
            ;;
        vnc)
            out=$(sh "$VNC_SH" "$([ "$on" = true ] && echo start || echo stop)" 2>&1); rc=$?
            [ "$rc" = 0 ] && msg="VNC 5900 $([ "$on" = true ] && echo '已启动' || echo '已停止')" || { ok=false; msg="$out"; }
            ;;
        grok)
            for dv in $GROK_DVS; do /usr/local/bin/sdv "$dv" "$([ "$on" = true ] && echo true || echo false)" >/dev/null 2>&1 || ok=false; done
            msg="Grok 入口已$([ "$on" = true ] && echo 开启 || echo 关闭)（仅 UI 入口；中国区后端仍限制）"
            ;;
        ussinject)
            # 零 .so 改动：bind-mount 注入包 + 18801 数据服务；仅重启 apviz，不碰 QtCar / AllPlay / 补丁
            if [ "$on" = true ]; then
                out=$(sh "$USS_INJECT_SH" 2>&1); rc=$?
                if [ "$rc" = 0 ]; then
                    echo on > "$USS_STATE" 2>/dev/null
                    msg="全向超声波雷达已开启（原厂车模 10 路真实厘米值 · 纯视觉模式同屏）"
                else
                    ok=false; msg="$out"
                fi
            else
                echo off > "$USS_STATE" 2>/dev/null
                umount -l "$USS_ASSET" 2>/dev/null
                for pid in $(/bin/pgrep -f 'TCP-LISTEN:18801,bind=127.0.0.1' 2>/dev/null); do kill "$pid" 2>/dev/null; done
                sv down apviz; sleep 1; sv up apviz
                alog "ussinject off: umount $USS_ASSET + apviz restart"
                msg='全向超声波雷达已关闭，已恢复原厂 ap_visualization.zip'
            fi
            ;;
        livesentry|dashcamunlock)
            # 与 webcam 组共用 QtCarServer/DV，避免与 59 点分组补丁重复 bind-mount 冲突
            if [ "$on" = true ]; then
                mkdir -p /tmp/dashcam
                printf '\n' > /tmp/dashcam/remote_dashcam_enabled
                printf '\n' > /tmp/dashcam/remote_photobooth_enabled
                chmod 770 /tmp/dashcam/remote_dashcam_enabled /tmp/dashcam/remote_photobooth_enabled 2>/dev/null || true
                for dv in $CAM_DVS; do /usr/local/bin/sdv "$dv" true >/dev/null 2>&1 || true; done
                msg='摄像头/远程录像标志与 DV 已开启（完整功能请同时开启 webcam 补丁组）'
            else
                rm -f /tmp/dashcam/remote_dashcam_enabled /tmp/dashcam/remote_photobooth_enabled
                for dv in $CAM_DVS; do /usr/local/bin/sdv "$dv" false >/dev/null 2>&1 || true; done
                msg='摄像头/远程录像标志与 DV 已关闭'
            fi
            ;;
        autouss)
            ok=false; msg='原生十格弧与视觉 3D 为硬二选一，2 点补丁实测无法同屏；请改用上方「USS 雷达」车模视图（只读 LocalDataValue 10 路实时厘米值，不改任何 .so）'
            ;;
        otaclean)
            ok=false; msg='删除 OTA 暂存为不可逆高危操作，未开放自动执行，请手动在终端处理'
            ;;
        *)
            case " $PATCH_GROUPS " in
                *" $id "*)
                    cur=" $(tr '\n' ' ' < "$PATCH_STATE" 2>/dev/null) "
                    if [ "$on" = true ]; then
                        case "$cur" in *" $id "*) ;; *) cur="$cur $id ";; esac
                    else
                        cur=$(printf '%s' "$cur" | sed "s/ $id / /g")
                    fi
                    csv=$(printf '%s' "$cur" | tr -s ' ' ',' | sed 's/^,//; s/,$//')
                    old=$(tr '\n' ',' < "$PATCH_STATE" 2>/dev/null | sed 's/^,//; s/,$//')
                    # 异步执行：QtCar 重启会打断 socat 长连接，后台重建并在失败时恢复旧状态
                    setsid sh -c "sh '$GROUPED' apply '$csv' >>'$LOG_FILE' 2>&1 || printf '%s\n' '$old' > '$PATCH_STATE'" \
                        >/dev/null 2>&1 </dev/null 9>&- &
                    # 注意：后台重建由 apply_realcar_grouped.sh 内部 flock 串行，HTTP 不持锁，避免 8800 被阻塞
                    msg="已提交补丁组重建（后台执行，约 15 秒后自动刷新）：${csv:-无 / 原厂}"
                    ;;
                *) ok=false; msg="未知开关：$id";;
            esac
            ;;
    esac
    printf '{"ok":%s,"msg":"%s","status":%s}' "$(json_bool "$ok")" "$(jesc "$msg")" "$(status_json)"
}

set_vnc_pass(){
    local pw="$1" ok=true msg out
    if ! printf '%s' "$pw" | grep -qE '^[A-Za-z0-9@.]{8,16}$'; then
        printf '{"ok":false,"msg":"访问码须为 8-16 位字母/数字/@/.","status":%s}' "$(status_json)"; return
    fi
    if ! grep -q '^PASS=' "$VNC_SH" 2>/dev/null; then
        printf '{"ok":false,"msg":"脚本中未找到 PASS 定义","status":%s}' "$(status_json)"; return
    fi
    sed -i "s/^PASS=.*/PASS=\"\${VNC_PASS:-$pw}\"/" "$VNC_SH"
    out=$(sh "$VNC_SH" start 2>&1); rc=$?
    [ "$rc" = 0 ] || ok=false
    msg="访问码已写入并重启 VNC（DES 前 8 位生效：${pw:0:8}）"
    printf '{"ok":%s,"msg":"%s","status":%s}' "$(json_bool "$ok")" "$(jesc "$msg")" "$(status_json)"
}

apply_patches(){
    local csv="$1" old
    old=$(tr '\n' ',' < "$PATCH_STATE" 2>/dev/null | sed 's/^,//; s/,$//')
    setsid sh -c "sh '$GROUPED' apply '$csv' >>'$LOG_FILE' 2>&1 || printf '%s\n' '$old' > '$PATCH_STATE'" \
        >/dev/null 2>&1 </dev/null 9>&- &
    printf '{"ok":true,"msg":"已提交补丁组重建（后台执行，约 15 秒后自动刷新）：%s","status":%s}' \
        "$(jesc "${csv:-无 / 原厂}")" "$(status_json)"
}

# ---------- 解析单个 HTTP 请求（Connection: close） ----------
read -r REQ_LINE || exit 0
METHOD=${REQ_LINE%% *}
REQ=${REQ_LINE#* }
REQ_PATH=${REQ%% *}
LEN=0
while IFS= read -r HDR; do
    HDR=${HDR%$'\r'}
    case "$HDR" in
        [Cc]ontent-[Ll]ength:*) LEN=${HDR#*: }; LEN=${LEN// /} ;;
    esac
    [ -z "$HDR" ] && break
done
BODY=''
if [ "${LEN:-0}" -gt 0 ] 2>/dev/null; then
    BODY=$(head -c "$LEN")
fi

case "$METHOD $REQ_PATH" in
    "GET /"|"GET /index.html") reply_html ;;
    "GET /api/status") reply_json "$(status_json)" ;;
    "GET /api/uss") reply_json "$(uss_json)" ;;
    "GET /api/log") reply_log ;;
    "POST /api/uss/mode")
        V=$(printf '%s' "$BODY" | sed -n 's/.*"vision"[[:space:]]*:[[:space:]]*\(true\|false\).*/\1/p')
        RESULT=$(set_uss_mode "$V"); alog "uss mode vision=$V"; reply_json "$RESULT"
        ;;
    "POST /api/switch")
        ID=$(printf '%s' "$BODY" | sed -n 's/.*"id"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')
        ON=$(printf '%s' "$BODY" | sed -n 's/.*"on"[[:space:]]*:[[:space:]]*\(true\|false\).*/\1/p')
        RESULT=$(switch_service "$ID" "$ON")
        alog "switch $ID=$ON"
        reply_json "$RESULT"
        ;;
    "POST /api/vnc/pass")
        PW=$(printf '%s' "$BODY" | sed -n 's/.*"pass"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')
        RESULT=$(set_vnc_pass "$PW"); alog "vnc pass"; reply_json "$RESULT"
        ;;
    "POST /api/patch/apply")
        CSV=$(printf '%s' "$BODY" | sed -n 's/.*"patches"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')
        RESULT=$(apply_patches "$CSV")
        alog "patch apply $CSV"
        reply_json "$RESULT"
        ;;
    *) reply_json '{"ok":false,"err":"not found"}' ;;
esac
