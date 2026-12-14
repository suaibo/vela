<p align="center">
  <img src="assets/brand/vela.png" alt="Vela 图标" width="96" height="96" />
</p>

<h1 align="center">Vela</h1>

<p align="center">
  <strong>面向中文学习者的个人英语口语 AI 搭子：实时语音对话、可核对的长期记忆，以及基于真实对话的词汇积累。</strong>
</p>

<p align="center">
  <a href="https://github.com/suaibo/vela/releases"><img src="https://img.shields.io/github/v/release/suaibo/vela?include_prereleases&label=Release&color=22c58b" alt="最新版本" /></a>
  <a href="https://github.com/suaibo/vela/actions/workflows/ci.yml"><img src="https://github.com/suaibo/vela/actions/workflows/ci.yml/badge.svg" alt="CI 状态" /></a>
  <img src="https://img.shields.io/badge/Platform-Android-3DDC84?logo=android&logoColor=white" alt="Android 平台" />
  <img src="https://img.shields.io/badge/Flutter-3.38.7+-02569B?logo=flutter&logoColor=white" alt="Flutter 3.38.7+" />
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-blue.svg" alt="MIT 许可证" /></a>
</p>

<p align="center">
  <a href="README.md">English</a> · <strong>简体中文</strong>
</p>

<p align="center">
  <a href="https://github.com/suaibo/vela/releases/tag/v1.0.0-beta.2"><strong>下载 Android APK (v1.0.0-beta.2)</strong></a> ·
  <a href="#快速开始">快速开始</a> ·
  <a href="#可选的自托管个人记忆服务">自托管记忆服务</a> ·
  <a href="#隐私与安全说明">隐私与安全</a> ·
  <a href="#开发测试与贡献">参与贡献</a>
</p>

---

Vela 是一款基于 Flutter 构建的英语口语练习应用：打开即可直接开聊，卡壳时自然切回中文求助，聊完自动整理地道表达与词汇记录，而不是用题海和固定剧本打断表达。当前以 Android 为主力平台，面向单人自用，使用你自己的 Gemini API Key，并支持可选的自托管个人记忆服务。

## 真实应用截图

以下截图均在独立 Android 15（API 35）环境中使用虚构示例数据真实截取：

<table>
  <tr>
    <td align="center" width="33%">
      <img src="docs/images/talk-home.png" alt="Vela 首页帆船与融合输入坞" width="240" /><br />
      <sub><strong>首页</strong> — 帆船港湾与融合输入坞</sub>
    </td>
    <td align="center" width="33%">
      <img src="docs/images/talk-chat.png" alt="对话中的实时字幕与求助入口" width="240" /><br />
      <sub><strong>对话中</strong> — 实时字幕、盲听与 How to say?</sub>
    </td>
    <td align="center" width="33%">
      <img src="docs/images/session-recap.png" alt="挂断后的通话回顾与地道表达卡片" width="240" /><br />
      <sub><strong>通话复盘</strong> — 时长、提及词与地道表达建议</sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="33%">
      <img src="docs/images/vocab.png" alt="词库页面与提及统计" width="240" /><br />
      <sub><strong>词库</strong> — 今日词单、连续记录与原句归属</sub>
    </td>
    <td align="center" width="33%">
      <img src="docs/images/memory.png" alt="记忆页面与可编辑事实" width="240" /><br />
      <sub><strong>记忆</strong> — 透明可编辑的习惯偏好与示例清理</sub>
    </td>
    <td align="center" width="33%">
      <img src="docs/images/settings.png" alt="设置页面与语音配置入口" width="240" /><br />
      <sub><strong>设置</strong> — 主题、音色、纠错风格与密钥配置</sub>
    </td>
  </tr>
</table>

## 一个真实的对话学习场景

> **学习者：** I knew I should book my checkup, but I kept… 拖着没去，怎么说？
>
> **Vela：** Putting it off.
>
> **学习者：** Right. I kept putting it off because I hate blood tests.

两天后聊到完全不同的话题时，学习者自己说出了 *"I put the dentist off again"*。

Vela 关注的关键细节是**「这个表达是谁在什么时候说出来的」**：
- **单机模式**如实记录「本机提及次数」（每通每词最多计 1 次），不会把一次问义或跟读误判为「已掌握」。
- **可选的个人记忆服务**进一步区分搭子先用（`assistant_use` / `assistant_first`）、紧接着跟说（`user_followup`）、同场稍后复用（`user_after_cue`）以及本人独立先用（`user_first`），同时支持从「How to say?」中自主决定是否收入借来的短语。

## 核心能力

- **无需 API Key 即可试用：** 内置离线文字演示模式，跳过密钥配置也能体验帆船首页、引导开场句、词单命中与挂断复盘。
- **Gemini Live 实时语音通话：** 采集 16 kHz 麦克风 PCM 流并通过 Android 原生 `AudioTrack` 流式播放 24 kHz 语音，支持随时打断清队、上下文滑动压缩与 `GoAway` 会话无缝续接。
- **低压力中英混聊与纠错：** 支持「聊完再润色」（默认）、「说不清时提醒」与「边聊边改」三种风格，通话中可随时点「How to say?」借半句。
- **可核对、可撤回的长期记忆：** 所有记忆卡片均透明可查、可置顶、可编辑或删除；语音中出现模糊更名时先追问确认，不静默覆盖旧事实。
- **围绕对话的词汇积累：** 自由维护今日练习词单（接入个人后端后额外提供基于 ECDICT 的 4,801 条离线考研词表检索），聊完回顾地道表达升级卡片。

## 快速开始

### 方式一：直接下载安装 Android 预发布 APK

1. 前往 [GitHub Releases](https://github.com/suaibo/vela/releases/tag/v1.0.0-beta.2) 下载 **`Vela-v1.0.0-beta.2.apk`** 与 **`SHA256SUMS.txt`**。
2. 安装前可核对 APK 的 SHA-256 校验值与签名证书指纹。
3. 在 Android 设备上安装（首次侧载按系统提示允许「安装未知应用」）。
4. **零配置先体验：** 首次引导第 3 步选择「暂不配置」或直接跳过，点首页输入框发送一句示例，挂断即可看到完整复盘页。
5. **开启实时语音：** 在「设置 → 语音服务与密钥」粘贴你自己的 [Google AI Studio Gemini API Key](https://aistudio.google.com/apikey)，点击「测试文字接口」确认连通后，首次发起语音通话按提示授权麦克风即可。

> **费用与配额提醒：** 实时语音与复盘直连你填写的 Gemini API Key（默认模型为 `gemini-2.5-flash-native-audio-preview-12-2025` 与 `gemini-2.5-flash`）。长通话前请在 Google AI Studio 确认你所在项目的免费额度与 [Gemini API 定价](https://ai.google.dev/gemini-api/docs/pricing)。

### 方式二：从源码构建

环境要求：Flutter **3.38.7+**、Dart **3.10.7+**、JDK **21**、Android SDK（**API 35/36**）、Node.js **22+**。

```sh
git clone https://github.com/suaibo/vela.git
cd vela
flutter pub get
flutter devices
flutter run -d <device-id>
```

使用仓库内置的官方 Gradle 8.14 Wrapper 构建 Android Debug APK：

```sh
flutter build apk --debug --no-pub
```

## 可选的自托管个人记忆服务

Vela 可以完全单机运行，不依赖任何后端。如果你希望在多台设备间同步结构化事实、词汇证据和 7 日进度，并用本地小模型（`llama.cpp` + `Qwen2.5-1.5B-Instruct` 与 ONNX `multilingual-e5-small`）配合自己的 PostgreSQL + pgvector 数据库处理记忆：

```sh
# 1. 下载并按 SHA-256 校验模型权重
python backend/ops/models.py "${XDG_STATE_HOME:-$HOME/.local/state}/vela/models"

# 2. 自动生成强随机凭据（存于仓库外）并启动本机服务
python backend/ops/personal.py start
```

服务默认仅监听回环地址 `127.0.0.1:56441`，并提供带校验和的备份与恢复脚本。完整部署、Android USB/HTTPS 接入及备份流程请阅读 [docs/self-hosting.md](docs/self-hosting.md)。

## 技术架构

```mermaid
flowchart LR
    APP["Flutter 客户端（Android / Web / 桌面）\n3D 帆船 · 原生 AudioTrack · SQLite · SecureStorage"]
    GEMINI["Gemini Live (WSS) 与 REST (HTTPS)\n直连用户自己的 API Key"]
    MEM["可选自托管记忆服务\nFastAPI · PostgreSQL + pgvector · Qwen 1.5B + E5"]

    APP <-->|"实时语音、字幕、工具调用"| GEMINI
    APP <-->|"HTTPS / 本机回环 HTTP（可选）"| MEM
```

详细模块划分、工作上下文预算、幂等挂断回执、时态事实版本控制以及脱敏 HTTP API 示例（[docs/V1_API_EXAMPLES.json](docs/V1_API_EXAMPLES.json)）请查看 [docs/architecture.md](docs/architecture.md)。

## 隐私与安全说明

- **无开发者云端与埋点：** 应用不含任何统计 SDK、广告追踪器或开发者托管服务器。
- **直连你指定的服务商：** 语音音频与当前对话上下文仅在通话时直接发送给 `generativelanguage.googleapis.com`（或你自己填写并信任的自定义代理主机）。
- **本机凭据保护：** Gemini API Key 与个人记忆访问令牌使用平台安全存储（`flutter_secure_storage`），并在 Android 备份规则中显式排除自动云备份与换机传输。
- **不长期囤积完整逐字稿或录音：** 通话不录制保存音频文件，实时字幕仅存在于会话内存中；可选记忆后端在内存完成提取，仅持久化结构化事实、会话回执，以及每场最多 8 条（每条不超过 240 字符）的词汇原句与你主动收入的借词表达。

完整隐私边界见 [docs/privacy.md](docs/privacy.md)，安全漏洞私密报告通道见 [SECURITY.md](SECURITY.md)。

## 开发、测试与贡献

在仓库根目录即可运行全部无密钥确定性检查：

```sh
flutter analyze --no-pub
flutter test --no-pub
node test/stage_visibility_test.mjs
flutter test --no-pub -j 1 backend/eval/call_release_test.dart backend/eval/vocab_live_test.dart
python tool/check_repo_links.py
```

- 自动化测试、PostgreSQL 迁移测试与局限说明：[docs/testing.md](docs/testing.md)
- 开发环境、提交约定与 PR 流程：[CONTRIBUTING.md](CONTRIBUTING.md)
- 问题反馈与功能建议：[GitHub Issues](https://github.com/suaibo/vela/issues)

## 已知限制（v1.0.0-beta.2）

- **语音模糊更名偶发漏追问：** 实时语音模型有时虽准确转写了用户的话，但未主动触发澄清工具调用（此前 3 次中文实测中 1 次触发追问，3 次均安全保留原事实未误写）。
- **长时间连续真人通话待进一步验证：** 已完成 1 小时协议级模拟续接与 17 分钟真实 Gemini Live 通话（含 1 次 `GoAway` 实测重连），完整 1 小时移动端网络真人连续通话尚未最终签收。
- **单人定位：** 客户端与可选后端均面向单人自用，不包含多租户账号体系。
- **预览模型生命周期：** 默认 Gemini 预览模型受上游停用日期影响，届时可在设置中更换模型名称。

## 许可证

本项目基于 [MIT License](LICENSE) 开源（`Copyright (c) 2026 suaibo`）。

仓库与发布包中包含的第三方字体、词典数据、前端库与依赖项保留其各自原始授权，详见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)（Android 安装包内同样完整携带，可在「设置 → 关于 Vela → 开源许可证」中离线查看）。
