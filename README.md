# Screen Q&A Bar

macOS 菜单栏小应用：框选屏幕上的任意区域 → Apple Vision 本地 OCR 读字 →
调用 DeepSeek 多采样投票作答 → 浮动面板显示答案，一键复制。

它是 [dsh-screen-qa](https://github.com/qiancheng19494/dsh-screen-qa) 的原生伴侣：
默认通过 `dsh-screen-qa` 插件的本地答题桥（`http://127.0.0.1:53410`）复用你已登录的
DeepSeek Harness 账号模型，无需额外配置 API Key；也可以直接填 DeepSeek API Key。

## 功能

- 菜单栏常驻，不占 Dock（`LSUIElement`）
- 全局快捷键 `⌃⌥Q`：框选截图 → OCR → 答题
- 「用剪贴板内容答题」：复制题目文字后直接出答案
- 结果面板：大字号最终答案、置信度（高/中/存疑）、一致度、耗时、推理摘要、复制按钮
- 设置：答题方式（DSH 本地桥 / 直连 API Key）、桥端口、模型、采样次数
- 一机一码授权：7 天全功能试用，购买授权码后在菜单栏「授权…」中激活，与本机机器码绑定

## 授权（一机一码）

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

## 从源码构建

```bash
swift --version   # Swift 5.9+ / Xcode Command Line Tools
cd screenqabar
./build.sh        # 产出 build/ScreenQABar.app、ScreenQABar-0.3.0.dmg、.zip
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
```

## 隐私与网络

- OCR 全部在本机用 Apple Vision 完成，图片不出本机。
- 授权校验只发送「授权码 + 机器码」（机器码是硬件标识的 SHA-256 摘要，不可逆）。
- 只有识别出的文字会发送给 DeepSeek（本地桥或 API）。
- API Key 存在 macOS 钥匙串（Keychain），不写配置文件。

## License

MIT
