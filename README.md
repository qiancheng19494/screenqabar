# Screen Q&A Bar

macOS 菜单栏小应用：框选屏幕上的任意区域 → Apple Vision 本地 OCR 读字 →
调用 DeepSeek 多采样投票作答 → 浮动面板显示答案，一键复制。

它是 [dsh-screen-qa](https://github.com/qiancheng19494/dsh-screen-qa) 的原生伴侣。
默认答题方式是 **云端额度**：App 自动创建一个与本机绑定的匿名账号，经
`https://q.wuyolo.com` 的 DeepSeek 代理答题，**无需安装 DSH、无需自己的 API Key**，
每日有免费额度；也可以在设置里改用 DSH 本地桥或自己的 DeepSeek API Key。

## 功能

- 菜单栏常驻，不占 Dock（`LSUIElement`）
- 全局快捷键 `⌃⌥Q`：框选截图 → OCR → 答题
- 「用剪贴板内容答题」：复制题目文字后直接出答案
- 结果面板：大字号最终答案、置信度（高/中/存疑）、一致度、耗时、推理摘要、复制按钮
- 默认**自动把最终答案复制到剪贴板**（结果面板里仍可再次复制）
- 设置：答题方式（云端额度 / DSH 本地桥 / 直连 API Key）、桥端口、模型、采样次数
- 「账号…」：可选登录 / 注册服务器账号（登录后云端额度记在该账号，答题记录跨设备同步；不登录则用本机匿名账号）
- 「答题历史…」：查看最近 50 条云端记录（时间 / 题目 / 答案），可搜索、复制选中行、导出 CSV
- 「追问」：结果窗里点一下，围绕本题继续问没看懂的地方，老师用上下文再讲一遍（会消耗账号额度）
- 「检查更新…」：从 GitHub Releases 检查新版本，可直接在 App 内下载 dmg、替换「应用程序」里的旧版本并自动重启
- 菜单栏直接显示账号与今日云端用量（如 `账号：wuyou · 今日 60/300000`）
- 一机一码授权：7 天全功能试用，购买授权码后在菜单栏「授权…」中激活，与本机机器码绑定

## 界面

0.5.0 起所有窗口统一为深色玻璃风格（与网页版登录卡一致）：渐变头部、圆角卡片、状态药丸、渐变主按钮。
授权窗 / 设置窗 / 结果窗 / 进度 HUD 全部重做；0.6.0 新增账号窗与答题历史窗；
0.9.0 结果窗新增「追问讲解」，历史窗支持搜索与 CSV 导出。
截图见 `../preview-mac-ui/`（0.6.0 新增账号/历史截图）。

## 三种答题方式

| 方式 | 需要什么 | 说明 |
| --- | --- | --- |
| **云端额度**（默认） | 无（试用或已授权即可） | App 自动注册与本机绑定的匿名账号，经 `q.wuyolo.com` 代理调用 DeepSeek，按账号每日额度计费 |
| DSH 本地桥 | 已装 DSH 并启用 `dsh-screen-qa` 插件 | 复用你已登录的 DeepSeek Harness 账号模型，本机回环通信 |
| DeepSeek API Key | 自己的 `sk-…` Key | 题目直接发往 `api.deepseek.com`，记在你自己的账户 |

云端额度账号的密码与令牌只存在 macOS 钥匙串：未登录时使用匿名机器账号（名字形如
`mac-<机器码前缀>-<随机>`），在「账号…」里登录服务器账号后改为使用该账号。
可在终端用 `ScreenQABar --cloud-status` 查看当前账号与今日用量。

## 账号与答题历史

- 菜单栏 →「账号…」：用户名 + 密码登录，或切到「注册」新建账号（用户名 2–20 位、密码至少 6 位）；
  登录后显示账号名与「云端额度 · 今日已用 / 每日额度」，可随时退出回到匿名账号。
- 菜单栏 →「答题历史…」：从服务器读取最近 50 条答题记录（时间、题目、答案），
  双击或点「复制选中」把该条记录复制到剪贴板；未登录时看的是本机匿名账号的记录。
- 记录由服务端 `/v1/chat/completions` 代理在答题时自动写入（2026-12 起），历史只在服务器上保存，
  App 不缓存原文。

## 授权

登录 owner/admin 账号时，客户端会自动向服务器领取一张「机器绑定、不限期」的免授权票据；普通账号仍走一机一码的授权码。（一机一码）

与 Windows 版 screen-qa 共用同一套授权服务：

- 首次启动自动进入 **7 天全功能试用**。
- 试用到期后需在菜单栏「授权…」中填写授权码（`SQA-XXXX-XXXX-XXXX`）激活。
- 授权码绑定本机**机器码**（菜单栏「授权…」→ 复制机器码）。换机需在服务端重新绑定。
- 激活成功后可在**离线状态**下使用最多 7 天，之后 App 会联网到授权服务器续验一次。

授权服务器默认 `https://q.wuyolo.com`（可在授权窗口的「授权服务器」栏修改）。
签发授权码需在 screen-qa 服务端执行 `python3 genkey.py new --days 365 --note 客户名`。

## 环境要求

- macOS 13+（Apple Silicon / Intel）
- 首次使用需授予「屏幕录制」权限：
  系统设置 → 隐私与安全性 → 屏幕录制 → 勾选 **Screen QABar**（授权后重启 App）
- 想用本地桥：DeepSeek Harness 里已启用 `dsh-screen-qa` 插件（桥端口默认 53410）
- 想用云端额度：能访问 `https://q.wuyolo.com`（无需任何配置）

## 从源码构建

```bash
swift --version   # Swift 5.9+ / Xcode Command Line Tools
cd screenqabar
./build.sh        # 产出 build/ScreenQABar.app、ScreenQABar-0.5.0.dmg、.zip
open build/ScreenQABar.app
```

`build.sh` 打包 dmg 需要写磁盘镜像，若在受限沙箱里运行会失败（`hdiutil: create failed`），
请在普通终端里运行。

## 命令行冒烟测试

```bash
ScreenQABar --ocr  shot.png                  # 只 OCR
ScreenQABar --answer "1+3 等于几？"           # 只答题（走当前答题方式）
ScreenQABar --capture full --out shot.png    # 只截屏
ScreenQABar --flow                           # 截屏 → OCR → 答题
ScreenQABar --license-status                 # 查看机器码 / 试用或授权状态
ScreenQABar --license-activate SQA-XXXX-XXXX-XXXX   # 命令行激活
ScreenQABar --license-deactivate             # 停用本机授权
ScreenQABar --cloud-status                   # 云端额度账号与今日用量
```

## 隐私与网络

- OCR 全部在本机用 Apple Vision 完成，图片不出本机。
- 授权校验只发送「授权码 + 机器码」（机器码是硬件标识的 SHA-256 摘要，不可逆）。
- 云端额度模式会向 `q.wuyolo.com` 注册一个匿名机器账号（密码/令牌存本机钥匙串），用于额度计费。
- 只有识别出的文字会发送给 DeepSeek（云端代理 / 本地桥 / 自己的 API Key）。
- API Key 存在 macOS 钥匙串（Keychain），不写配置文件。

## License

MIT
