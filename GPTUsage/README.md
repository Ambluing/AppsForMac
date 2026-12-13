# GPTUsage

GPTQuotaBar 是一款 macOS 菜单栏应用，每 3 秒读取一次 Codex 额度。

顶部七个刻度标出当前周额度周期的第几天。上方横条显示周剩余额度，下方横条显示 5 小时剩余额度。点击图标可查看当前预期用量和重置时间。

## 本地构建

需要 macOS 13 或更高版本、Swift 5.9 或更高版本，以及已登录的 Codex CLI。

```sh
cd GPTUsage
sh build-app.sh
sh build-dmg.sh
```

应用与安装包生成在 `dist/` 目录。
