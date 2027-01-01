# 额度岛 · QuotaIsland

在 Mac 屏幕顶端点一下小猫，查看 AI 额度、重置时间和运行内存。收起面板后，可以把半透明的总览、天气和暂存站留在桌面上。

![小猫的待机与点击动画](docs/kitty.gif)

## 在自己的 Mac 上运行

需要 macOS、Xcode 或 Apple Command Line Tools。项目直接用 Swift 和 AppKit 构建，无需安装第三方依赖。已在 Apple 芯片 Mac 上测试编译。

1. 点击绿色 **Code → Download ZIP**，解压后在终端进入包含 `build.sh` 的文件夹。也可以用访达右键文件夹，选择在文件夹位置新建终端窗口。
2. 运行下面两行。若还没有编译工具，可先运行 `xcode-select --install` 完成安装。
3. 确认可用后，可以把 `build/额度岛.app` 拖进「应用程序」。需要开机启动时，在系统设置的「登录项与扩展」中添加它。

```sh
bash build.sh
open "build/额度岛.app"
```

构建脚本只做本地临时签名，不会自动安装或添加登录项。重新构建前请移走原来的 `build/额度岛.app`。退出时打开面板设置，选择「退出额度岛」。

## 额度从哪里来

| 页面 | 数据来源和限制 |
| --- | --- |
| GPT / Codex | 读取本机 `~/.codex/sessions` 中的用量事件，也可从归档计算历史。共享显示会合并到 GPT 一行。Codex 额度不能代表所有 ChatGPT 聊天模型的上限。 |
| Claude | 只读取桌面客户端的 `~/Library/Application Support/Claude/plan-usage-history.json`。额度岛不会为查询额度主动向 Claude 发送请求。 |
| Antigravity | 使用 `/Applications/Gemini.app/Contents/Helpers/agy usage --json`。这个命令依赖本机客户端和登录状态，可能联网。路径或输出格式变化时可能无法更新。 |

优先看面板上的更新时间。缺少本地记录、刚换设备或上游文件格式改变时，可能只看到旧值或空白。支持手动录入的页面可自行填写。请以服务商显示的额度为准。

## 功能和权限

- **桌面卡片**　可调透明度和位置。天气默认隐藏，打开后使用 Open-Meteo 的城市级预报。预设北京和上海，可在 [Weather.swift](Sources/Weather.swift) 更换名称和经纬度，并同步修改 [WeatherView.swift](Sources/WeatherView.swift) 的提示文字。时间按中国标准时间显示，无需定位权限。
- **暂存站**　支持拖放、粘贴和一键复制。自动记录剪贴板和新截图默认关闭，可在暂存站菜单单独打开。最多保留 12 条，退出清空临时条目。敏感内容过滤可能遗漏，处理私密信息前请暂停记录。
- **微信**　点击微信按钮后才加载文件传输助手，通过内嵌网页扫码。网页结构或登录限制可能影响接收。点按下载的文件保存在「下载/额度岛收件」，退出后仍保留。
- **音乐**　播放时显示封面、进度和控制按钮。依赖系统 MediaRemote 私有接口，兼容性因系统和播放器而异。汽水音乐可选用辅助功能读取播放栏，封面可能从播放器提供的地址下载。
- **内存**　点击内存百分比查看进程。结束应用前请保存文稿，强制退出有丢失未保存内容的风险。

天气数据来自 [Open-Meteo](https://open-meteo.com/)，按 [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) 使用。界面会对温度取整并将天气代码转换为中文和图标。
