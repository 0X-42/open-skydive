<p align="center">
  <a href="assets/openskydive-logo.svg"><img src="assets/openskydive.png" width="112" alt="OpenSkydive 应用图标"></a>
</p>

# OpenSkydive

OpenSkydive 是 macOS 菜单栏里的开源桌面助手。告诉它「在访达里搜索周报」，它会根据屏幕内容找到搜索框、输入关键词，再检查结果。

## 快速开始

需要 Apple Silicon Mac、macOS 14+ 和包含 Swift 6 的 Xcode 命令行工具。安装 [uv](https://docs.astral.sh/uv/) 或 Python 3.11+ 后，在项目根目录运行以下命令。

```bash
make app
make open
```

首次启动按引导授予权限。选择 **Demo** 可用固定脚本预演，无需密钥。要执行自己的任务，在 **Settings → Models** 选择 OpenAI、Anthropic、Gemini、OpenRouter 或 **Local**（Ollama）。

在菜单栏面板输入指令，或按住 **Control + 空格** 说话。语音默认由 OpenAI 转写，即使选了本地模型也要配置 `OPENAI_API_KEY`。

- **Dry-run** 显示计划和指针落点，不点击、不输入。
- **Background** 在目标应用内操作，保留鼠标当前位置。
- **Drive** 控制真实键鼠，需先在 **Settings → Safety** 中允许。

点击 **Stop** 停止任务。启用输入监控后，也可在一秒内连按两次 **Esc**。

使用云端服务时，画面和语音可能离开本机。**Live** 会持续采集语音和画面，详见[隐私与权限](SECURITY.md)。

## 工作原理

![助手读取指令和画面，规划操作并检查风险，必要时请求确认，执行后再用新画面检查结果。](assets/workflow.png)

[Swift 客户端](app/Sources)负责采集屏幕、接收语音和执行操作。[Python 服务](src/openskydive)通过 WebSocket 与客户端通信，调用模型规划任务并检查风险。

![系统架构图。Swift 客户端通过 WebSocket 连接 Python 服务，服务调用本地或云端模型。](assets/architecture.png)

<details>
<summary>查看菜单栏和指针状态（浅色 / 深色）</summary>

<p align="center">
  <img src="assets/openskydive-popover-light.png" width="45%" alt="浅色菜单栏面板">
  <img src="assets/openskydive-popover-dark.png" width="45%" alt="深色菜单栏面板">
</p>

![浅色模式下的指针状态](assets/openskydive-states-light.png)
![深色模式下的指针状态](assets/openskydive-states-dark.png)

</details>

用 `make doctor` 检查环境，`make test` 运行测试。更多信息见[贡献指南](CONTRIBUTING.md)和 [MIT 许可证](LICENSE)。

## 友情链接

- [LINUX DO](https://linux.do)：新的理想型社区
