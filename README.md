# Tela Infinite Canvas

为 Tela Studio 增加 LibTV 风格的本地无限画布：节点编排、素材引用、分组、资产库、批量导出与删除等功能。

本项目是第三方本地增强工具，不包含 Tela Studio 本体、模型、素材或付费接口。使用前需要已经安装并可正常运行 Tela Studio。

- GitHub 仓库：<https://github.com/Alice414/tela-infinite-canvas>
- 最新发布：<https://github.com/Alice414/tela-infinite-canvas/releases/latest>
- 发布压缩包：<https://github.com/Alice414/tela-infinite-canvas/releases/download/v0.1.6/tela-infinite-canvas-v0.1.6.zip>

> 说明：Tela Studio `v0.5.4` 及以上版本已内嵌官方无限画布，优先使用官方版本；本仓库仅用于旧版 Studio / 内核兼容兜底和实验功能维护。

## 功能

- 无限画布、缩放、平移、框选、节点连线与复制。
- 图片、视频、音频素材节点，支持从本地拖入文件。
- 提示词中通过 `@` 选择已连接素材，并自动插入 `<Picture 1>`、`<Video 1>`、`<Audio 1>` 等引用标记。
- 素材库：
  - 视频、图片、仅看收藏分类。
  - 素材缩略图、时间、大小和分页。
  - 星标收藏。
  - 多选导出为原格式文件，或真实删除本地素材。
- 节点分组：
  - 框选多个节点创建分组。
  - 自定义分组名称。
  - 按住分组背景即时拖动整组。
  - 解散分组但保留节点。
- 画布状态、节点、连线和分组保存在浏览器本地。
- 提供独立画布页面和可选浏览器扩展注入方式。

## 环境要求

- Windows 10/11。
- Tela Studio `v0.5.4` 及以上优先使用官方内嵌画布；本包兼容旧版 `0.5.22` / `0.5.3` 等运行环境。
- Tela Studio 自带的 Python 运行环境可正常使用。
- 画布仅访问本机 `127.0.0.1` 服务，不依赖外部云 API。

## 安装

1. 解压发布压缩包。
2. 双击 `安装画布.bat`。
3. 安装程序会自动查找 Tela Studio 目录；如果没有找到，会提示手动输入包含 `run_tela.py` 和 `studio` 文件夹的目录。
4. 安装完成后，安装器会备份并接管桌面原 Tela 图标；以后双击原来的 Tela Studio 图标即可进入画布。也可以双击 `Tela无限画布` 快捷方式。

安装程序只会复制画布相关文件、备份并接管桌面快捷方式，不会删除 Tela 本体、用户素材、任务记录或模型文件。需要恢复原图标时运行 `恢复Tela原始图标.bat`。

## 启动与使用

- 桌面启动链会自动发现或启动 Tela 后端、画布代理，并以 Edge 应用窗口打开 Tela 主页。
- 可直接访问 `http://127.0.0.1:17860/static/canvas.html` 进入独立画布页。
- 如果 Tela 顶部没有标签，启动器会自动加载浏览器扩展，页面右下角会固定显示 `∞ 画布` 按钮。
- 画布数据保存在当前浏览器的 localStorage 中；清理浏览器站点数据会清除画布布局。
- 素材删除会删除 Tela 素材目录中的原文件及同名元数据，请谨慎使用。

## 卸载

双击发布包中的 `卸载画布.bat`，或运行：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\卸载画布.ps1
```

卸载只会移除本项目复制的画布文件和桌面快捷方式，不会删除 Tela Studio、生成视频、图片、任务记录或模型。

## 目录结构

```text
tela-infinite-canvas/
├─ canvas/
│  ├─ tela-canvas.js
│  ├─ tela-canvas.css
│  ├─ canvas.html
│  └─ canvas_inject_proxy.py
├─ canvas-browser-extension/
│  ├─ content.js
│  └─ manifest.json
├─ scripts/
│  ├─ install.ps1
│  ├─ uninstall.ps1
│  ├─ start_canvas.ps1
│  ├─ launch_tela_canvas.ps1
│  ├─ takeover_tela_shortcuts.ps1
│  ├─ restore_tela_shortcuts.ps1
│  ├─ diagnose_canvas.ps1
│  ├─ 安装浏览器入口.bat
│  ├─ 接管Tela桌面图标.bat
│  └─ 恢复Tela原始图标.bat
├─ 启动Tela画布桌面端.vbs
├─ 安装画布.bat
├─ 卸载画布.bat
├─ 诊断画布.bat
├─ 接管Tela桌面图标.bat
├─ 恢复Tela原始图标.bat
├─ 粉丝更新说明.txt
├─ CHANGELOG.md
└─ LICENSE
```

## 可选浏览器扩展

如果代理注入被新版 Tela 的 CSP 策略拦截，可双击 Tela 目录中的 `安装浏览器入口.bat`，或在 Edge/Chrome 中打开 `edge://extensions` / `chrome://extensions`，开启开发者模式，选择“加载已解压的扩展程序”，加载 `canvas-browser-extension` 目录。

扩展会在 Tela 页面右下角固定显示 `∞ 画布` 按钮；画布浮层不可用时，会直接打开 `/static/canvas.html`。扩展方式需要 Tela 页面与画布静态资源可被浏览器访问；推荐普通用户使用一键安装脚本。

## 隐私与安全

- 画布不收集账号、提示词、素材或任务数据。
- 所有请求均发往本机 Tela 服务或本地画布代理。
- 资产删除、文件导出和目录打开均在本机执行。
- 请勿在来源不明的 Tela 版本或共享电脑上使用批量删除功能。

## 已知限制

- 不同 Tela 版本的前端结构可能变化，若官方更新后入口消失，需要重新适配注入脚本。
- 画布布局目前保存在浏览器 localStorage，不支持多设备自动同步。
- 资产库扫描范围以当前 Tela 素材目录为准。
- 本项目不提供 Tela 破解、绕过授权、绕过完整性校验或付费功能解锁。

## 开源协议

本项目使用 MIT License，详见 `LICENSE`。

## 反馈

欢迎提交 Issue、功能建议和 Pull Request。提交问题时请尽量附上：

- Tela Studio 版本。
- Windows 版本。
- 画布版本号。
- 复现步骤和控制台报错。
- 相关截图或日志；上传前请隐藏账号、路径和个人素材信息。
