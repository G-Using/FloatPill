# FloatPill · 悬浮消息胶囊

来消息时，在**屏幕边缘**弹出一个胶囊：App 图标 + 未读数，贴在边框上，点一下直接进对应聊天窗口。
胶囊可拖动（自动吸附到最近的左右边缘）、可长按关闭、可设置自动消失；每个 App 单独开关。

> 设备环境：iPhone 14 Pro Max / iOS 16.5（RootHide）+ iPhone 8 Plus / iOS 16.7（rootless）
> 包格式：rootless（`/var/jb`），`arm64 + arm64e` 双切片

## 功能

| 功能 | 说明 |
|---|---|
| 边缘胶囊 | 通知到达时从屏幕边缘弹出，圆角只做内侧，看起来像从边框里长出来的 |
| 图标 + 未读数 | 同一个 App 连续来消息只占一个胶囊，数字累加（>99 显示 99+） |
| 点击直达会话 | 直接复用系统通知的 `defaultAction`（和点横幅完全同一条路径），微信/QQ 会落到具体聊天窗口 |
| 拖动吸附 | 上下拖动改位置，松手吸附到最近的左/右边缘，位置持久化 |
| 长按关闭 | 长按 0.55s 收起该胶囊 |
| 自动消失 | 0–30 秒可调，0 表示一直留着 |
| 按 App 开关 | 主页只放一个「选择应用」入口，点进去从**已安装的 App 列表**（带图标、已开启的排前面）逐个开关，默认只开微信 + QQ |
| 保留系统横幅 | 想只留胶囊就把「保留系统横幅」关掉 |

## 安装

```bash
# 把 CI 产出的 deb 传到手机后
dpkg -i com.gusing.floatpill_0.2.0_iphoneos-arm64.deb
# 或者直接用 Sileo / Filza 点开安装，装完自己注销一次
```

装完第一次需要**注销（respring）**，之后改设置都不用。

## 设置

设置 → 悬浮胶囊：

- **通用**：启用 / 保留系统横幅 / 显示未读数字 / 点击直达会话
- **应用**：点「选择应用…（已开启 N 个）」进入分页，从已安装 App 里挑选；只有开着的才会弹胶囊
- **外观**：贴在屏幕左侧、自动消失秒数
- **其他**：发送测试胶囊（不依赖真实通知，先验证胶囊长什么样）、清除全部胶囊、查看诊断信息

> 面板主页由 `Root.plist` 驱动，App 分页由 `AppSwitch.plist` 模板逐行生成。
> 动态列表**必须**用 `[specifier setName:]` 改显示名——写 `label` 属性是无效的
> （PSTableCell 只读 `name`，这个坑让 0.1.0 里所有行都显示成「应用」）。

## 诊断信息怎么看

「查看诊断信息」里五个字段，按顺序排查：

| 字段 | 说明 |
|---|---|
| 插件加载 | `v0.3.0 · iOS 16.5 · 入口=YES` 说明 dylib 已进 SpringBoard、钩子方法存在；显示「—」说明没注入（先注销） |
| 窗口 | `scene · 430×932` = 胶囊窗口建起来了；「—」= 从没建过（连测试胶囊都没弹） |
| 钩子入口 | 有值 = 抓到过通知；一直「—」= 钩子没命中 |
| 最近一条 | App + 通知标题 |
| 当前胶囊 | 当前在屏幕上挂着的胶囊数量 |

## 收不到胶囊怎么查

1. 面板 →「发送测试胶囊」。**有胶囊** = UI 与偏好都正常，问题只在通知抓取；**没有** = 窗口没建起来（把机型/iOS 版本告诉我）。
2. 面板 →「查看诊断信息」：
   - `抓取入口` 有值 = 钩子命中了，`最近一条` 会显示 App + 标题；
   - 一直显示「还没抓到通知」= 钩子没命中，需要换 hook 点（把系统版本告诉我，我补 hook）。
3. 确认「启用」+ 对应 App 的开关都是开的；默认只开微信和 QQ。

## 已知限制

- 只在 **SpringBoard** 注入，所以胶囊会盖在所有 App 之上，但**锁屏界面**上也会显示。
- 胶囊目前按「App」聚合，一个 App 只占一个位置，点击进的是**最新那条**消息的会话。
- 横屏只做了重新布局，没有专门适配。
- 如果通知来源 App 没有实现默认动作（极少数），点击退化为「打开 App」。

## 目录

```
FloatPill/
├── Tweak.xm                     # 钩 SBNotificationBannerDestination -postNotificationRequest:
├── FPCore.m                     # 偏好读取 / 通知解析 / Darwin 通知
├── FPPillUI.m                   # 胶囊窗口、胶囊视图、拖动吸附、自动消失
├── FPCompat.h                   # 公共声明 + 私有 API 声明
├── FloatPill.plist              # 注入范围（仅 SpringBoard）
├── FloatPillPrefs/              # 设置面板
│   ├── FPRootListController.m   # 主页 + 应用选择分页（运行时枚举已安装 App）
│   └── layout/                  # 入口 plist + bundle 资源
└── .github/workflows/build.yml  # macos-15 + theos + iPhoneOS14.5.sdk 出 deb
```

## 构建

```bash
export THEOS=/opt/theos
make package FINALPACKAGE=1
```

Windows 本地没有 theos，deb 一律走 GitHub Actions（`.github/workflows/build.yml`）。
