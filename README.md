<p align="center">
  <img src="assets/hero-banner.svg" alt="Freely Banner" width="100%">
</p>

<p align="center">
  <strong>简体中文</strong> · <a href="README.en.md">English</a>
</p>

<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-2563EB?style=flat-square" alt="License: MIT"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-0F172A?style=flat-square&logo=apple" alt="macOS 14+">
  <img src="https://img.shields.io/badge/Apple%20Silicon-arm64-334155?style=flat-square" alt="Apple Silicon">
  <img src="https://img.shields.io/badge/Stack-Swift%20%2B%20Python-475569?style=flat-square" alt="Swift + Python">
  <img src="https://img.shields.io/badge/Local%20LLM-Qwen%20%2F%20Ollama%20%2F%20MLX-0284C7?style=flat-square" alt="Local LLM">
  <img src="https://img.shields.io/badge/WeChat-Deep%20Integration-07C160?style=flat-square" alt="WeChat Integration">
</p>

<p align="center">
  <b>Freely</b> 是一款极简瓷白风 macOS 桌面 AI 实操助手：通过语音或文字下达指令，在看懂当前屏幕与系统控件树的基础上，用不抢占物理鼠标的 <b>144 Hz 虚拟指针</b>替你真正把事办完。
</p>

---

## 界面实拍

<table>
  <tr>
    <td width="50%" align="center">
      <img src="assets/freely-settings.png" alt="Freely 模型与大脑设置页" width="100%">
      <br><sub><b>模型与大脑</b>：本地模型 / 云端接口一键切换，填好地址按确认或回车才检测，告别盲目轮询与繁琐参数</sub>
    </td>
    <td width="50%" align="center">
      <img src="assets/freely-pointer.png" alt="Freely 144Hz 虚拟指针与外观设置页" width="100%">
      <br><sub><b>144 Hz 指针与外观</b>：原生锐利箭头跟随、像素级零延迟锁定、蓝宝石涟漪反馈与屏幕标注开关</sub>
    </td>
  </tr>
</table>

---

## 核心亮点

- **极简瓷白双栏设置 & 胶囊命令框**
  - 采用苹果系统级瓷白与石板灰视觉体系，左侧菜单栏常驻，随时呼出胶囊命令框；支持中键快捷开合（轻点打开或提交，长按 0.65 秒紧急刹车）。
  - 「模型与大脑」直接拆分为 **本地模型** 与 **云端 API** 两大块，自动识别已加载模型，仅在点击确认或按回车时触发探测。
- **144 Hz 虚拟蓝点指针（后台静默不抢鼠标）**
  - 原生支持后台无侵入执行（辅助功能树 + 进程投递），非原生控件自动回退至毫秒级闪回点击并在动作后立刻归位物理鼠标，工作与后台执行互不干扰。
  - 可选系统原生光标融合：AI 干活时指针呈现蓝宝石同心涟漪（聆听内收、思考扩散），随时一动鼠标或双击 `Esc` 立即接管。
- **本地与云端大模型无缝接入**
  - 开箱支持本地 OpenAI 兼容推理接口（千问 3.8 / 千问 4、Ollama、oMLX / LM Studio）以及云端 OpenAI、Anthropic Claude、Google Gemini、Volcengine Ark、OpenRouter 与 Codex CLI 订阅。
  - 内置速度档位与 `think=false` 低延迟调优，减少无效长思考等待。
- **macOS 微信全链路深度适配**
  - **动态视觉定位**：内置 Vision 几何与局部文字识别定位器，自适应任意微信窗口位置与宽高缩放。
  - **防发错人硬拦截**：点击输入框或发送按钮前强制校验顶部聊天标题（`chat_header`），支持常见同音错别字模糊兜底，一旦目标不匹配立刻拦停提示并先去搜索切换联系人。
  - **原子长按发纯文字朋友圈**：内置 `long_press X Y [MS]` 原子指令（默认 2200 ms），并在派发层对纯文字朋友圈任务自动兜底将短点升级为原位长按，直达纯文字编辑框而不误触相册选图。
  - **无损传文件 & 表情收藏发送**：支持 `copy` 剪贴板快照无损发送桌面视频与文件（发送完自动恢复原剪贴板内容），支持精确切换至 `♡` 收藏表情页发图。
- **浏览器防重刷 & 多层安全护栏**
  - 自动去重同一网址的重复 `open` 与未经请求的 `Cmd+R` 刷新，避免页面刚滑一半被重新打断。
  - 涉及发送、删除、付款、密码等高风险操作必须经过安全门控；所有截屏帧、本地记忆与钥匙串密钥默认仅保存在本机。

---

## 整体架构

```mermaid
flowchart LR
  U["用户语音 / 胶囊命令框输入"] --> UI["Swift 菜单栏应用 (Freely.app)"]
  UI -->|"实时截图 + 辅助功能控件树 + 微信实时定位"| WS["本地 WebSocket 会话引擎 (Python)"]
  WS -->|"当前帧 + 提示词规则 + 安全状态"| LLM["大脑模型 (本地千问 / Ollama / MLX 或云端 API)"]
  LLM -->|"流式行命令 (click / long_press / type / copy)"| GUARD["派发拦截与安全护栏 (防发错人 / 防重刷 / 确认门)"]
  GUARD -->|"校验后原子指令"| EXEC["Swift 事件执行器 (AX 后台优先 / HID 闪回)"]
  EXEC -->|"虚拟光标与 144Hz 涟漪同步反馈"| UI
```

---

## 支持的模型与服务商

| 类型 | 支持对象 | 默认接入方式 | 典型场景 |
| :--- | :--- | :--- | :--- |
| **本地推理** | Qwen 3.8 / Qwen 4、Ollama、oMLX、LM Studio | 填写本地接口地址（如 `http://127.0.0.1:18888/v1`）并点确认 | 零成本隐私运行、毫秒级首字响应 |
| **云端 API** | OpenAI、Anthropic、Google Gemini、Volcengine Ark、OpenRouter | 切换至「云端 API」并填入对应接口密钥 | 复杂长链路网页与跨应用规划 |
| **订阅鉴权** | Codex CLI（ChatGPT 订阅） | 通过本机已登录的 Codex CLI 免单独填密钥直接调用 | 复用已有 ChatGPT 订阅额度 |

---

## 环境要求

- **操作系统**：macOS 14.0+（强烈建议 Apple Silicon M 系列芯片）
- **构建工具**：Xcode Command Line Tools（`xcode-select --install`）与 Swift 工具链
- **运行环境**：Python 3.11+（推荐 3.13）及 `uv` / `pip`
- **系统权限**：需在「系统设置 → 隐私与安全性」中为 `Freely.app` 开启 **辅助功能** 与 **屏幕录制** 权限（语音输入另需 **麦克风**）
- **开箱体验**：首次启动会在桌面自动生成一个直达快捷方式方便查找，并支持菜单栏与设置页一键开启「登录时打开 Freely」开机自启

---

## 从源码构建与运行

```bash
# 1. 克隆仓库
git clone https://github.com/jenmenxu-ctrl/Freely.git
cd Freely

# 2. 一键创建 Python 虚拟环境、安装大脑与语音依赖、写入配置并编译签名 Freely.app
#    （FREELY_LOCAL_SIGN=1 会创建本机持久签名证书，后续重编不会丢失辅助功能与录屏权限）
FREELY_LOCAL_SIGN=1 ./scripts/install.sh

# 3. 安装到「应用程序」并启动
ditto app/build/Freely.app /Applications/Freely.app
open -a /Applications/Freely.app
```

如需单独启动或调试 Python 大脑后端，并在本地运行测试套件：

```bash
# 启动大脑服务（默认监听 127.0.0.1:8766，中文语音识别）
python3 -m freely.cli serve --host 127.0.0.1 --port 8766 --stt-language zh

# 运行 Swift 核心单元测试
cd app && swift test --filter "FreelyCoreTests|BrainProcessTests|KeychainDraftTests"

# 运行 Python 回归测试
PYTHONPATH=. pytest tests/test_guards.py tests/test_commands.py tests/test_brain.py
```

---

## 项目结构

```text
Freely/
├── app/                         # macOS 原生客户端（Swift / AppKit / SwiftUI）
│   ├── Sources/FreelyCore/    # 指令语法解析、事件规划、坐标映射、多语言本地化
│   ├── Sources/FreelyClient/  # 截屏采集、AX/HID 执行器、144Hz 虚拟指针浮层、微信视觉定位
│   ├── Sources/FreelyApp/     # 菜单栏主程序、胶囊命令框、设置双栏界面与快捷键管理
│   └── scripts/bundle.sh        # Release 打包、内置大脑捆绑与本地签名脚本
├── src/freely/                # Python 大脑协调端与安全门控
│   ├── brain/                   # 视觉理解主循环、提示词模板、防重刷状态机
│   ├── server/                  # WebSocket 会话调度、微信防发错人与纯文字朋友圈长按升级
│   ├── providers/               # 本地 OpenAI 兼容模型与各大云端模型适配器
│   └── safety/                  # 动作风险评估、确认弹窗门控与紧急刹车机制
├── assets/                      # README 矢量头图与干净界面实机截图
├── protocol/                    # 客户端与大脑通信协议规范
└── tests/                       # Swift 与 Python 单元及集成回归测试
```

---

## 安全与隐私承诺

- **本地优先**：屏幕截图帧、会话历史、`~/.freely/` 下的本地配置与钥匙串密钥默认全部留在本机处理，除非你主动切换到远程云端接口。
- **实时刹车**：任何时候连续按下两次 `Esc`、长按鼠标中键或物理移动鼠标触发急停，都会立刻中止后续全部操作并释放按键状态。
- **高危动作必拦截**：发送消息、删除文件、付款提交或密码输入等不可逆操作均有规则与模型双层把关，未经你点击确认绝不越权放行。

---

## 作者与开源协议

- **Author**：`jenmenxu`
- **License**：基于 [MIT License](LICENSE) 开源
