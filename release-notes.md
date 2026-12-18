# Tela Infinite Canvas v0.1.5

修复部分粉丝电脑上“Tela 主页能打开，但画布代理没有启动、顶部和右下角都没有入口”的问题。对应画布资源版本 `20261217q`。

## 本次修复

- 桌面启动器和旧版启动脚本现在会按顺序查找：
  1. Tela 目录内的 `python_embeded\python.exe`；
  2. 正在运行的 Tela Worker 所使用的 Python；
  3. 系统 `python` 命令。
- 自动探测 Tela 真实后端端口，兼容 Tela 0.5.22 等版本直接占用 `17860` 的情况；画布代理会使用 `17870` 等空闲端口。
- 画布代理识别 Tela 后端时增加首页 HTML 兜底，避免 `/api/status` 字段差异导致误判。
- 诊断脚本现在会显示 Python 路径、进程角色、后端端口、画布代理日志和 `canvas-desktop-launch.log`。
- 修复安装后运行“诊断画布.bat”仍查找 `scripts\diagnose_canvas.ps1` 的路径问题。

## 粉丝使用方式

1. 解压 `tela-infinite-canvas-v0.1.5.zip`。
2. 双击 `安装画布.bat`。
3. 安装完成后，双击原来的 Tela Studio 桌面图标，或双击桌面的 `Tela无限画布`。
4. Tela 页面顶部或右下角会出现“∞ 画布”入口。

如果安装后原图标没有变化，运行 Tela 目录中的 `接管Tela桌面图标.bat`。需要恢复原始图标时，运行 `恢复Tela原始图标.bat`。

## 兜底入口

如果页面仍未显示按钮，可直接访问：

`http://127.0.0.1:17860/static/canvas.html`

如果 `17860` 被 Tela 主程序占用，实际画布代理端口可能是 `17870` 等；以诊断报告或 `canvas-desktop-launch.log` 为准。

## 注意

- 接管快捷方式前会把原 `.lnk` 备份到 `canvas-backups\shortcuts`。
- 画布布局保存在浏览器 localStorage；桌面启动器使用独立 `edge-profile`，首次打开相当于新的浏览器配置。
- 批量删除会删除本地原文件及同名元数据。
- 本项目不包含 Tela 本体、模型、素材或付费接口。
