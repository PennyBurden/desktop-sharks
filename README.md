# 桌面鲨鱼 · Desktop Sharks

锤头鲨、大白鲨、鲸鲨和长尾鲨在壁纸上游动。桌面坐标决定每个 ASCII 字符，鲨鱼的轮廓决定哪些字符显露。深色背景显浅字，浅色背景显深字。

设置里可以切换俯视和侧视、指定品种或随机添加、增减数量、调整全部或单个品种的大小，以及开启鼠标避让。鱼群配置保存在本机。

## Windows

[下载 Windows 运行包](https://github.com/PennyBurden/desktop-sharks/releases)

Windows 版为预览版。Intel 和 AMD 电脑选择 x64，ARM Windows 电脑选择 ARM64。解压下载的压缩包，双击 **DesktopSharks.exe**。运行包包含 .NET 运行环境。首次运行会打开设置，之后可以双击程序或点击任务栏通知区域的鲨鱼图标打开。图标也可能在隐藏图标菜单里。

取色跟随系统提供的图片、纯色和幻灯片。第三方视频壁纸使用 Windows 提供的图片或底色取色。应用按显示器刷新率安排动画，并在设置里显示实际提交帧率。Windows 预览包未做代码签名，已交叉编译，桌面层和实机帧率仍待 Windows 桌面验证。

配置保存在 **%LOCALAPPDATA%\DesktopSharks\settings.json**。

## macOS

双击应用启动。点击菜单栏鲨鱼图标或再次双击应用，即可打开设置。应用可以在获得 macOS 授权后，从系统动态壁纸的当前画面取色。详见 [macOS 版说明](macOS/README.md)。

## 构建

Windows 版需要 [.NET 10 SDK](https://dotnet.microsoft.com/download/dotnet/10.0)。在仓库根目录执行。

    dotnet publish windows/DesktopSharks.csproj -c Release -r win-x64 --self-contained true -p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true -p:DebugType=none -o dist/win-x64

将命令里的 **win-x64** 改为 **win-arm64** 可生成 ARM64 版。发布目录中包含应用和 .NET 运行时许可文本。GitHub Actions 也可以构建两种架构的运行包。

在装有 Xcode 命令行工具的 Mac 上构建 macOS 版。

    bash macOS/build.sh

GitHub Actions 也会构建并检查包含 Apple 芯片和 Intel 版本的 macOS 通用包。

Windows 掩模沿用 macOS 版的曲线和摆尾动作。若调整了这些轮廓，可以在 Mac 上运行 **bash windows/tools/export-masks.sh** 更新 Windows 的掩模资源。
