# 家账

多套房的水、电、燃气、物业费、暖气费记账 App。当前是可运行的骨架版本，包含数据模型和 3 个核心页面。

## 已实现

- **总览**：按月归集居住支出、费用构成、水电燃气余额与预计可用天数、用量估算、余额/账单提醒。
- **记余额**：打点式余额快照，按「期初余额 + 期间充值 − 期末余额」反推区间扣费；支持记充值、抄表校准。
- **余额曲线**：单账户余额走势、当月进行中区间、跨月估算、区间明细。
- 底部导航的「报表 / 房产 / 我的」目前是占位页。

## 技术栈

Flutter · Riverpod · Drift(SQLite) · fl_chart

## 运行

开发机为 Windows 时：

```bash
flutter pub get
flutter run -d windows     # 桌面窗口调试，最快
# 或连接 Android 设备/模拟器：
flutter run
```

Android 构建需要安装 Android Studio（含 Android SDK）；Windows 桌面调试需要 Visual Studio 的「使用 C++ 的桌面开发」工作负载。iOS 需要 macOS + Xcode。

正式包首次启动是空的，不会写入样例数据；只有调试运行时才会自动写入一套样例数据（3 套房、近 4 个月余额、物业费与暖气费账单）。

## 修改数据表后

`lib/data/database.g.dart` 已包含在仓库里，直接运行即可。如果修改了 `lib/data/database.dart` 中的表结构，需要重新生成：

```bash
dart run build_runner build
```

## 目录

```
lib/
├── data/          # Drift 表结构、数据库、种子数据、Riverpod providers
├── domain/        # 纯计算：区间反推、月度归集、提醒、金额格式化
├── ui/
│   ├── screens/   # 总览 / 记一笔 / 余额曲线
│   ├── widgets/   # 卡片、标签等通用组件
│   └── theme.dart # 配色与主题
└── main.dart      # 入口、底部导航
```

## 校验

```bash
flutter analyze
flutter test
```

## 自动构建与部署（GitHub Actions）

仓库已配置 `.github/workflows/ci.yml`，每次推送到 `main` 分支会自动：

1. **构建 Android APK** → 发布到仓库的 **Releases** 页面（一个持续更新的 `latest` 预发布），下载 `home-ledger-*.apk` 到手机安装即可。同时在 Actions 的 Artifacts 里留一份备份。
2. **构建 Web 版** → 部署到 **GitHub Pages**，手机/电脑浏览器打开即可使用（适合 iOS 免安装查看）。

### APK 下载地址

每次构建完成后，提供两个下载地址：

- **Cloudflare 加速（国内优先）**：`https://home-ledger.naisyoda.com/apk/home-ledger.apk`
  由 `cloudflare_worker.js` 的 `/apk/` 路由反代 GitHub `latest`，走 Cloudflare 节点，国内速度更好。
- **GitHub 原始地址**：`https://github.com/soldier009/home-ledger-app/releases/download/latest/app-release.apk`

两个地址都始终指向最新的 `latest` 预发布。浏览器有缓存时可在链接后加 `?v=<提交号>` 强制刷新。

### 首次使用需要做两件事

- 在 GitHub 仓库 **Settings → Pages → Build and deployment → Source** 选择 **GitHub Actions**。
- 推送代码后，在仓库的 **Actions** 页面查看构建进度；Releases 页面出现 APK、Pages 出现绿色对勾即完成。

> Web 访问地址：`https://<你的 GitHub 用户名>.github.io/<仓库名>/`

### 本地手动构建

```bash
flutter build apk --release        # 产物：build/app/outputs/flutter-apk/app-release.apk
flutter build web --release        # 产物：build/web
```

> Web 部署在子路径时需加 `--base-href "/<仓库名>/"`；国内访问还必须加 `--no-web-resources-cdn`，否则 CanvasKit 会从被墙的 gstatic 加载导致白屏。CI 已自动带上这两个参数，无需手动设置。
