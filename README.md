# Deutschland News Desk

一个本地运行的德国政治、经济新闻看板。它使用公开 RSS 源抓取新闻，在浏览器里按今日、近 7 天、政治、经济、关键词筛选展示。

## 启动

在这个目录打开 PowerShell，然后运行：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\Start-DeutschlandNews.ps1
```

浏览器打开：

```text
http://localhost:8765
```

如需换端口：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\Start-DeutschlandNews.ps1 -Port 8899
```

## 每天自动打开

如果希望每天早上 8 点自动打开新闻看板，运行：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\Install-DailyReminder.ps1 -At 08:00
```

取消自动打开：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\Uninstall-DailyReminder.ps1
```

## 调整新闻源

默认新闻源在 `feeds.json`。你可以添加或删除 RSS 源，字段说明：

- `id`: 唯一标识
- `name`: 页面显示名称
- `url`: RSS 或 Atom 地址
- `category`: `politics` 或 `economy`
- `language`: `de` 或 `en`

主程序会缓存抓取结果 20 分钟，点击页面右上角刷新按钮会强制重新抓取。

