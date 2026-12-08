# 小八 macOS 鼠标指针套装（Hachiware Cursor for macOS）

一套专为 macOS（已实测适配 **macOS 26 Tahoe / Apple Silicon**）打造的 2D 日式手绘风**小八（Hachiware）**鼠标指针皮肤与原生切换工具，包含 13 种全场景高清透明光标（1024×1024 母版、自动渲染 1× / 2× / 4× Retina 清晰度）、顶部菜单栏自动守护以及一键恢复系统默认指针。

![小八鼠标指针总览](hachiware-cursor/%E6%80%BB%E8%A7%88.png)

## 主要特性

- **13 种全场景 2D 手绘小八光标**：覆盖普通选择、文本输入（I-Beam 热点精准校准在小八左手）、按钮/链接点击小手（`pointingHand`）、后台运行、垂直/水平/斜向窗口缩放、移动抓手、帮助选择、不可用禁止、忙碌等待与精确选择。
- **原生适配 macOS 26 Tahoe**：同时注册 `Arrow`/`ArrowS`、`IBeam`/`IBeamS` 与 `com.apple.cursor.0`–`43` 及浏览器别名（共 51 个注册目标），兼容 Safari、Chrome、Electron 应用及系统原生界面。
- **菜单栏自动守护，解决息屏亮屏后按钮小手还原问题**：监听亮屏唤醒（`NSWorkspaceScreensDidWakeNotification`）、系统休眠唤醒、锁屏解锁、显示器重配置，并每 3 秒轻量巡检 `com.apple.cursor.13`（按钮小手）与主指针，一旦被 macOS 窗口服务重置即无闪烁静默补回。
- **安全可逆、一键还原**：首次运行自动将系统原版指针备份至 `~/Library/Application Support/NaiwaCursor/SystemDefault.plist`，随时可一键恢复 macOS 默认指针，无需关闭 SIP，无需管理员密码。
- **支持双主题扩展**：内置原生切换面板支持在「小八」与「奶蛙」之间切换，也支持 32 / 44 / 56 / 68 pt 四档指针尺寸与可选开机自启。

## 快速安装

### 方式一：直接下载预编译 App（推荐）

1. 前往 [Releases 页面](https://github.com/derricksimon/hachiware-cursor-macos/releases/latest) 下载 `HachiwareCursor-macOS-v1.1.0.zip` 并解压。
2. 将 `小八鼠标指针.app` 拖入「应用程序」文件夹（或桌面）后双击打开，点击「启用小八指针」即可。
   - 如首次打开提示未公证开发者，可在「系统设置 → 隐私与安全性」底部点击「仍要打开」。

### 方式二：源码一键编译安装

需要 macOS（建议 macOS 13+，已针对 macOS 26 Tahoe 验证）和 Xcode Command Line Tools（如未安装可先运行 `xcode-select --install`）。

```bash
git clone https://github.com/derricksimon/hachiware-cursor-macos.git
cd hachiware-cursor-macos
chmod +x install.sh
./install.sh
```

脚本会自动完成以下操作：

1. 编译原生 Objective-C 程序并打包为 `~/Applications/小八鼠标指针.app`
2. 在桌面创建 `小八鼠标指针.app` 快捷方式
3. 立即应用 44 pt 小八指针并启动右上角菜单栏守护图标

### 恢复系统默认指针

- **方式一**：点击屏幕右上角菜单栏的小八图标，选择「恢复 macOS 系统默认指针」
- **方式二**：双击桌面上的「小八鼠标指针.app」，在面板中点击「恢复系统默认」
- **方式三**：在终端运行 `./install.sh --restore`

### 命令行用法

```bash
APP="$HOME/Applications/小八鼠标指针.app/Contents/MacOS/NaiwaCursor"

"$APP" --apply --theme hachiware --size 44   # 应用小八主题（支持 32/44/56/68）
"$APP" --status                              # 查看当前激活状态与 core.13 完整性
"$APP" --restore                             # 恢复 macOS 默认指针
```

### 可选：添加「奶蛙」双主题支持

本仓库仅包含原创小八素材。如果你希望在切换面板中同时使用第三方 [`65636/naiwa-cursor`](https://github.com/65636/naiwa-cursor) 皮肤，可在项目根目录克隆后重新运行 `./install.sh`：

```bash
git clone https://github.com/65636/naiwa-cursor.git naiwa-cursor
./install.sh
```

## 目录结构

```text
hachiware-cursor-macos/
├── README.md                          # 项目说明文档
├── install.sh                         # 一键编译、打包、安装与还原脚本
├── src/
│   └── NaiwaCursor.m                  # macOS 原生指针注册引擎与菜单栏守护源码
├── assets/
│   └── HachiwareIcon.icns             # 应用图标
└── hachiware-cursor/
    ├── 总览.png                        # 13 种光标状态总览与热点标注图
    ├── manifest.json                  # 光标状态与 256 坐标系热点配置
    └── cursor_assets/masters/         # 13 张 1024×1024 透明 PNG 母版
```

## 常见问题

- **部分 App 内指针未变化**：部分专业软件或自定义绘制指针的游戏/网页会自行渲染光标图像，不受系统光标注册表影响。
- **辅助功能指针颜色设置**：如果在「系统设置 → 辅助功能 → 显示 → 指针」里修改过自定义指针填充/轮廓颜色，建议点击「还原颜色」，避免 macOS 接管指针绘制。
- **重启后保持生效**：打开桌面「小八鼠标指针.app」勾选「开机登录时自动重新应用当前指针皮肤」即可。

## 致谢

- 灵感参考 [`65636/naiwa-cursor`](https://github.com/65636/naiwa-cursor)
- macOS 26 Tahoe 私有 CoreGraphics / SkyLight 光标注册机制参考 [`writronic/MaCursor`](https://github.com/writronic/MaCursor) 与 [`Mousecape`](https://github.com/alexzielenski/Mousecape) 社区方案

## 开源协议与说明

- 本项目源码采用 [MIT License](LICENSE) 开源。
- 光标贴纸美术风格为同人二次创作，仅供个人免费非商业桌面美化与学习交流使用。
