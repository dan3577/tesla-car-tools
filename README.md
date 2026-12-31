# Car Tools（Tesla INFOZ 车机工具箱）

面向 Tesla INFOZ 车机的本地 WebApp 工具箱：以独立 Chromium WebApp 运行在车机内，提供全向超声波雷达投射、SSH / VNC 远程维护入口、Grok 入口及功能补丁开关管理。全部服务仅监听 `127.0.0.1` / 车机内网，不依赖外网。

> 本项目为非官方社区工具，与 Tesla, Inc. 无关。修改车机系统存在风险，请自行评估并备份原始数据。

## 功能

- **全向超声波雷达**：零 `.so` 改动，向原厂 Godot 泊车可视化资源注入场景脚本，在车模水平面投射 10 路 `PARK_USS_*` 真实厘米值与方向光束；跟随原厂数据，有值显示、无值隐藏。
- **SSH 远程终端**（2222）：恢复 sshd 监听并放行内网网段，使用 ed25519 公钥认证（密钥需自行生成，仓库不含任何私钥）。
- **远程桌面**（5900）：x11vnc 绑定内网地址，支持触摸注入；访问码请首次部署后立即修改。
- **Grok 入口**：仅切换 UI 入口 DV，中国区后端仍受官方限制。
- **功能补丁草稿管理**：9 组逐字节校验的补丁开关，草稿勾选后一次「应用更改」，由 `flock` 串行重建避免并发冲突（补丁脚本本身不在本仓库内）。
- **D/R 档可用**：`webapp.json` 中 `allowInDrive: true`，行驶中也可打开 Car Tools 查看状态；驾驶时请勿操作与行车安全无关的设置。

## 目录结构

```
.
├── car-tools-ui.html                 # WebApp 界面（原生 JS，无构建依赖）
├── car-tools-api.sh                  # bash + socat 本地 HTTP API（车机无 python3）
├── car-tools-start.sh                # 跨 netns 8800 桥接启动器（Unix socket + socat）
├── register.sh                       # 注册 WebApp 图标到应用菜单
├── app.conf / cartools.png           # 旧版 Qt 入口配置与图标
├── webapp/tesla.cartools/            # Chromium WebApp 描述与图标
│   ├── config                        # Chromium 实例配置（chromium-nointernet netns）
│   ├── webapp.json                   # WebApp 元数据（allowInDrive: true）
│   ├── webappLocData_*.json          # 中英文菜单文案
│   └── *_cartools.png                # 图标与加载图
├── LICENSE
└── README.md
```

## 部署（车机 root）

1. 将本仓库内容复制到 `/home/tesla/car-tools/`（其中 `webapp/tesla.cartools/` 保持相对路径）。
2. 复制 `car-tools-ui.html` 到 `/home/tesla/car-tools/index.html`，`car-tools-api.sh` 与 `car-tools-start.sh` 到 `/home/tesla/`。
3. 执行 `sh /home/tesla/car-tools/register.sh`（会重启 QtCar，约 10 秒黑屏，请在停车状态操作）。
4. 执行 `sh /home/tesla/car-tools-start.sh` 启动 8800 本地 API；在应用菜单打开 **Car Tools**。
5. 首次部署后请立即在「SSH / VNC 访问码」页修改默认 VNC 访问码（DES 认证仅前 8 位有效）。

## 隐私说明

本仓库不含任何私钥、VNC 密码、车辆识别信息、设备名、账号、手机号或原厂专有二进制文件。界面中的 VNC 访问码为占位符 `CHANGE_ME_NOW`，脚本中的内网地址（如 `192.168.0.2`）仅为示例，请按实际网络调整。

## 致谢

- [ZZctines/tesla-infoz-drive-modes-tlssc](https://github.com/ZZctines/tesla-infoz-drive-modes-tlssc) —— 自动换挡 / TLSSC / USS 十区等能力门控研究
- [Bu-TianLie/tesla-cn-live-camera-mod](https://github.com/Bu-TianLie/tesla-cn-live-camera-mod) —— 车机摄像头与远程哨兵研究
- Tesla INFOZ 社区逆向与 WebApp 方案 contributors

## 许可

MIT，详见 [LICENSE](LICENSE)。
