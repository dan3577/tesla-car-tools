# Car Tools · Tesla INFOZ 车机工具箱

面向 **Tesla INFOZ（x86_64，2026.26.200.11 CN 实测）** 的本地 WebApp 工具箱。以独立 Chromium WebApp 运行在车机内，提供全向超声波雷达投射、SSH / VNC 远程维护入口、Grok 入口以及功能补丁开关管理。全部服务仅监听 `127.0.0.1` 与车机内网，**不依赖外网、不改动原厂 `PARK_USS_status` 等安全 DV**。

> 本项目为非官方社区工具，与 Tesla, Inc. 无关。修改车机系统存在风险，请自行评估并完整备份原厂数据；驾驶时请勿操作与行车安全无关的设置。

## 功能一览

顶部置顶即时小栏（**不进入草稿、即时生效，雷达置顶**）：

| 功能 | 说明 |
| --- | --- |
| **全向超声波雷达** | 零 `.so` 改动：向原厂 Godot 泊车可视化资源注入场景脚本，把 10 路 `PARK_USS_*` 逐探头厘米值与方向光束投射在**车模水平面**（世界坐标固定，不随摄像头视角漂移）。完全跟随原厂数据：**有有效值就显示、空 / `<invalid>` 就隐藏**；不修改任何原厂安全 DV，不重启 QtCar / AllPlay。 |
| **SSH 远程终端** | 恢复 `sshd_tesla` 监听 `0.0.0.0:2222`，放行内网网段，仅公钥认证；仓库不含任何私钥。 |
| **远程桌面** | `x11vnc-dev` 绑定车机内网 `5900`，XDamage 增量帧 + 纯 bash 多点触摸注入；访问码由部署者自行设置（DES 认证仅前 8 位有效）。 |
| **Grok 入口** | 仅切换 UI 入口 DV；中国区后端仍受官方限制。 |

功能补丁草稿管理：

- 9 组逐字节校验的补丁开关（theater / allgear / webcam / otahide / vent / intro / smartsummon / norestart / autoshift）。
- 草稿勾选 → 一次「应用更改」，由 `flock` 串行重建避免并发冲突；失败自动回滚状态文件。
- **D/R 档可用**：`webapp.json` 中 `allowInDrive: true`，行驶中也可打开 Car Tools 查看状态。
- **自动换挡标注**：在 2026.26.200.11(CN) 固件下，4 处补丁只放开中控「控制 → 动态」的开关，`SmartShiftManager` 底层依赖未满足（`primed:false`），系安全带踩刹车不会自动挂挡；界面已标注「仅放开开关 · 待 OTA」，待官方 OTA 支持后生效。补丁字节与车辆设置均保持原样。

## 目录结构

```
.
├── car-tools-ui.html                 # WebApp 界面（原生 JS，无构建依赖）
├── car-tools-api.sh                  # bash + socat 本地 HTTP API（车机无 python3）
├── car-tools-start.sh                # 跨 netns 8800 桥接启动器（Unix socket + socat）
├── register.sh                       # 注册 WebApp 图标到应用菜单
├── app.conf / cartools.png.b64       # 旧版 Qt 入口配置与图标（备用，png 由 register.sh 解码）
├── webapp/tesla.cartools/            # Chromium WebApp 描述与图标
│   ├── config                        # Chromium 实例配置（chromium-nointernet netns）
│   ├── webapp.json                   # WebApp 元数据（allowInDrive: true）
│   ├── webappLocData_*.json          # 中英文菜单文案
│   └── *_cartools.png.b64            # 图标与加载图（base64 文本，register.sh 首次运行自动解码为 png）
├── LICENSE
└── README.md
```

## 环境要求

- 已获取 root 的 Tesla INFOZ 车机（`/home` 持久但 `noexec`，`/` 为只读 squashfs）。
- 车机内置工具：`/bin/bash`、`socat`、`ss`、`ip`、`iptables`、`sv`、`ldvs`、`get-local-dv`、`x11vnc-dev`。**车机没有 python3**，因此 API 与启动器均为 bash 实现。
- 全向超声波雷达还需要 Godot 原车模资源注入包（由外部部署链提供，本仓库不含原厂 `.so` 或资源包）。
- 功能补丁组还需要 `/home/tesla/apply_realcar_grouped.sh` 与原厂 `.so` 基线（不在本仓库内）；**即时小栏与雷达投射不依赖补丁脚本**。

## 部署（车机 root 执行）

1. 把本仓库文件复制到车机：
   ```sh
   # UI 与 API
   scp car-tools-ui.html root@<车机IP>:/home/tesla/car-tools/index.html
   scp car-tools-api.sh car-tools-start.sh root@<车机IP>:/home/tesla/
   # WebApp 描述与图标
   scp -r webapp/tesla.cartools root@<车机IP>:/home/tesla/car-tools/webapp/
   scp register.sh root@<车机IP>:/home/tesla/car-tools/
   ```
2. 注册 WebApp（脚本会自动把 `*.png.b64` 解码为 png；菜单只在 QtCar 启动时读取，会重启 QtCar 并黑屏约 10 秒，**务必在停车状态执行**）：
   ```sh
   sh /home/tesla/car-tools/register.sh
   ```
3. 启动本地 API（幂等，可重复执行）：
   ```sh
   sh /home/tesla/car-tools-start.sh
   ```
4. 在车机应用菜单打开 **Car Tools**，首次部署后立即在首页「维护工具」区的 VNC 瓦片中修改默认访问码（点「写入」生效）。
5. 若使用内网 SSH / VNC，请按实际网络修改 `iptables` 放行网段与 `vnc_bind_lan.sh` 的监听 IP（脚本中的 `192.168.0.x` 仅为示例）。

## 接口与验证

本地 API 监听 `127.0.0.1:8800`（`chromium-nointernet` netns），主 netns 通过 `/tmp/car-tools-api.sock` 承载：

| 方法 | 路径 | 用途 |
| --- | --- | --- |
| GET | `/` | 返回 `car-tools-ui.html` |
| GET | `/api/status` | 服务、开关与补丁状态 |
| GET | `/api/uss` | 10 路 `PARK_USS_*` 逐探头厘米值（无数据为 `null`） |
| GET | `/api/log` | 操作日志 |
| POST | `/api/switch` | 即时开关（`{"id":"ussinject|ssh|vnc|grok","on":true}`） |
| POST | `/api/uss/mode` | 切换 USS / 纯视觉显示源 |
| POST | `/api/vnc/pass` | 修改 VNC 访问码 |
| POST | `/api/patch/apply` | 一次应用草稿补丁组 |

常用检查命令（车机 root）：

```sh
sh /home/tesla/car-tools-start.sh
ss -xl | grep car-tools-api.sock
ip netns exec chromium-nointernet ss -lnt | grep 8800
ss -lntp | grep -E '18801|2222|5900'
tail -30 /home/tesla/car-tools-api.log
```

## 常见问题与解决办法（FAQ）

**Q1：车机里打开 Car Tools 显示空白 / 连接被拒绝（`127.0.0.1:8800` 拒绝）？**
A：Chromium 运行在独立 netns `chromium-nointernet`，只有 lo，访问不到主 netns 的 `127.0.0.1`。必须执行 `sh /home/tesla/car-tools-start.sh`：它会在主 netns 建 Unix socket `/tmp/car-tools-api.sock`，再在 `chromium-nointernet` 内用 `socat` 把 `127.0.0.1:8800` 桥接到该 socket。Unix socket 跨 netns 可见，不受隔离影响。

**Q2：应用了新 UI 但车机还是旧页面？**
A：常驻 Chromium 会缓存页面。执行 `sv restart chromium` 重载 `WebApp.tesla.cartools`（不要重启 `chromium-app` / AllPlay）；再用 `curl` 或 `GET /` 核对服务端返回的 HTML 哈希是否已更新。

**Q3：API 偶发返回空响应 / 开关没反应？**
A：API 是 bash + socat 单请求进程，某些 HTTP 客户端会提前关闭 stdin。用 `curl -s --max-time 8 http://127.0.0.1:8800/api/status` 验证，或检查 `/home/tesla/car-tools-api.log` 是否有 `switch ...` 记录。补丁应用会持 `flock`，并发点击请等上一次「应用更改」完成。

**Q4：为什么 `/home/tesla/*.sh` 直接执行报 `Permission denied`？**
A：`/home` 挂载为 `noexec`，脚本不能直接 `./xxx.sh` 执行，必须用解释器调用：`sh /home/tesla/car-tools-start.sh`、`/bin/bash /home/tesla/car-tools-api.sh`。`car-tools-start.sh` 里也已用 `EXEC:"/bin/bash $API"` 显式指定解释器。

**Q5：全向超声波雷达在 P 档 / 驻车时不显示光束，是不是坏了？**
A：不是。原厂 USS 何时输出数据由车身控制器决定，本功能**只跟随原厂数据**：`PARK_USS_*` 有效时显示厘米值与水平面光束，空 / `<invalid>` 时自动隐藏；不伪造数据、不强制唤醒传感器。D/R 低速靠近障碍物时即可看到对应探头读数。

**Q6：光束方向会随摄像头视角变化吗？**
A：不会。投射坐标固定在车模水平面（Godot 世界坐标 `Y=0.80`），用 `Camera.unproject_position()` 投影到屏幕，切换视角只改变观察角度，不改变光束指向。

**Q7：D / R 档打不开 Car Tools 窗口？**
A：检查 `webapp/tesla.cartools/webapp.json` 的 `"allowInDrive"` 必须为 `true`；修改后需复制到 `/run/thirdparty/web-apps/tesla.cartools/webapp.json` 与 `/usr/tesla/UI/assets/web-apps/tesla.cartools/webapp.json`，并 `sv restart qtcar` 让菜单重新读取。

**Q8：VNC 能连上但输入密码总失败？**
A：x11vnc 的 DES 认证**只取访问码前 8 位**。在首页「维护工具」区的 VNC 访问码输入框设置并点「写入」后，脚本会写入 `PASS="${VNC_PASS:-...}"` 并重启 `vnc_bind_lan.sh`；请用前 8 位连接，且不要包含特殊字符。

**Q9：VNC 鼠标能动但触摸无效？**
A：原厂车机没有标准 uinput 触摸设备，项目使用纯 bash 向 `/dev/input/screenshare-touch` 注入 `Pointer` 事件；执行触摸脚本需使用 `/bin/bash`（`>&9` 在 `sh` 下会报错），并确保 `screenshare-touch` 节点存在且权限正确。

**Q10：SSH 2222 不通？**
A：依次确认 `ss -lntp | grep 2222`、`iptables -L INPUT -n | grep 2222`、`/home/tesla/.ssh/sshd_tesla.conf` 与公钥是否已导入 `authorized_keys`。车机重启后 `/tmp` 清空会丢临时规则，用 Car Tools 的「SSH 远程终端」开关或 `restore_2222.sh` 恢复。若车机防火墙默认策略为 `DROP`，务必先放行再断开当前连接。

**Q11：点击「应用更改」后 QtCar 黑屏或补丁没生效？**
A：补丁应用会重启 QtCar（约 10 秒）；若超时未恢复，查看 `/home/tesla/car-tools-patch.log` 与原厂 `.so` 基线校验结果。固件升级后原厂字节变化，逐字节校验会主动拒绝应用以防破坏——请仅在匹配的固件版本上使用，并用备份的原厂 `.so` 恢复。

**Q12：中控「控制 → 动态」里出现了「自动换挡」，但系安全带踩刹车不自动挂挡？**
A：这是已知限制，不是操作错误。补丁只让设置项与能力函数恒真，当前 2026.26.200.11(CN) 固件的 `SmartShiftManager` 依赖未满足（`primed:false`），全组 SmartShift DV 保持 `@invalid`。请勿伪造硬件能力或挡位 DV 硬触发（涉及整车换挡安全链路），等官方 OTA 到支持版本后自然生效。

**Q13：车机重启后这些功能还在吗？**
A：`/home` 分区持久，已复制的脚本与 WebApp 目录保留；但 `/tmp` 的 Unix socket、18801 数据流与 `iptables` 临时规则会清空。插拔 A 触发盘触发恢复链会自动重跑部署与 `car-tools-start.sh`；也可手动执行 `sh /home/tesla/car-tools-start.sh` 与雷达注入启动脚本恢复。

**Q14：如何彻底卸载 / 回退？**
A：在功能补丁页关闭全部补丁组并「应用更改」以恢复原厂 `.so` 挂载；关闭置顶小栏各即时开关；删除 `/usr/tesla/UI/assets/web-apps/tesla.cartools` 并 `sv restart qtcar`。原厂 Godot 资源包通过解除 bind-mount 并重启 `apviz` 恢复。

**Q15：车辆休眠唤醒后，雷达读数不刷新 / 页面像卡住了？**
A：车辆休眠时原厂 DV 总线会短暂无响应。新版脚本对每次 `get-local-dv` / `ldvs` 都加了 0.6s 超时：首路超时后其余探头直接返回 `null`（页面不再卡死），并保持 4Hz 轮询，唤醒后自动恢复实时值；车模端超过 1.5s 收不到新帧会清空陈旧光束与标签，不会留下残影。`vnc_watchdog.sh` 同时负责保活 18801 数据流与注入包 bind-mount（需 `/home/tesla/car-tools-ussinject.state` 为 `on`，在首页开关一次即写入）。

**Q16：车辆休眠唤醒后，车机工具 App 打不开、提示「无法访问」？**
A：这不是车辆 IP 问题——App 访问的是本机回环 `http://127.0.0.1:8800/`，和车机局域网/外网地址无关。休眠唤醒后 `chromium-nointernet` netns 可能被重建（`lo` 被复位为 DOWN）或 netns 内的 `socat` 桥接进程丢失，导致 8800 无监听（或监听但后端 socket 失效），Chromium 直接报「无法访问」；另外旧版 API 读取 DV 无超时会卡住页面（见 Q15）。新版 `car-tools-start.sh` 每次执行都会：① 确保 netns 内 `lo` 为 UP；② 用 1.5s 超时探测 `http://127.0.0.1:8800/index.html`，失败则清理残留监听并重建 API Unix socket / `socat` 桥接；由 `vnc_watchdog.sh` 与 `revwatch.sh` 每 15s / 每 3s 双保险调用。更新后如仍遇到，可手动执行 `sh /home/tesla/car-tools-start.sh` 并查看 `/home/tesla/car-tools-api.log`。

## 隐私说明

本仓库不含任何私钥、VNC 密码、车辆识别信息、设备名、账号、手机号或原厂专有二进制文件。界面中的 VNC 访问码为占位符 `CHANGE_ME_NOW`，脚本中的内网地址（如 `192.168.0.2`）仅为示例，请按实际网络调整。

## 致谢

- [ZZctines/tesla-infoz-drive-modes-tlssc](https://github.com/ZZctines/tesla-infoz-drive-modes-tlssc) —— 自动换挡 / TLSSC / USS 十区等能力门控研究
- [Bu-TianLie/tesla-cn-live-camera-mod](https://github.com/Bu-TianLie/tesla-cn-live-camera-mod) —— 车机摄像头与远程哨兵研究
- Tesla INFOZ 社区逆向与 WebApp 方案 contributors

## 许可

MIT，详见 [LICENSE](LICENSE)。
