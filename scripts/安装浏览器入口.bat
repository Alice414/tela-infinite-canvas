@echo off
chcp 65001 >nul
cd /d "%~dp0"

echo [Tela 无限画布] 正在打开浏览器扩展页面...
start "" "ms-edge://extensions"

echo [Tela 无限画布] 正在打开扩展文件夹...
explorer "%~dp0canvas-browser-extension"

echo.
echo 请在 Edge 中完成以下操作：
echo 1. 打开左下角或右上角的“开发人员模式”。
echo 2. 点击“加载解压缩的扩展”。
echo 3. 选择刚打开的 canvas-browser-extension 文件夹。
echo 4. 回到 Tela 页面按 Ctrl+F5 刷新。
echo.
echo 加载成功后，Tela 右下角会出现紫色“∞ 画布”按钮。
echo 如果使用 Chrome，可在地址栏输入 chrome://extensions 后按同样步骤加载。
echo.
pause
