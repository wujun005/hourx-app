# HourX App

## 最新测试版本：1.0.4（5）（2026-11-19）

消费者账户删除申请流程已随两端新包上传。正式 `oai` 库的 V101/V102/V103 已代执行并验收：两张新表、时间字段修复及仅超级管理员可用的处理菜单；正式健康检查、审核账号登录与删除状态查询均返回200。没有提交真实账户的删除申请。

- **Android**：1.0.4（5）已于北京时间11月19日23:00面向原内部测试轨道发布，保留原测试名单。Play当前显示“已面向内部测试人员发布 / 尚未审核”，未公开上架。[参与测试](https://play.google.com/apps/internaltest/4699869112995121966) · [发布记录](output/releases/hourx-home-1.0.4-5-play-publication.json)。
- **iOS**：1.0.4（5）上传和Apple处理均已完成，加入原 **HourX Team Beta** 外部组（11名测试员、3个构建），已提交Beta审核，当前“正在等待审核”；通过后自动通知。旧版1.0.2（3）仍为“正在测试”。[TestFlight记录](output/releases/ios-testflight-release-1.0.4-5-20261119.json)。

426项Flutter全量测试、36项后端针对性测试和27项网页/后台测试通过；网页生产构建及相关功能类型检查通过。修正时间字段默认值后另以隔离MySQL与针对性SQL测试核验。Android包通过原上传签名、生产配置、新图标及16KB兼容检查；实际上传iOS IPA的签名、包名/版本及新增删除入口API均已核验。

[Android AAB](output/releases/hourx-home-1.0.4-5-production.aab) · [实际上传iOS IPA](output/releases/hourx-home-ios-1.0.4-5-uploaded.ipa) · [SQL与分发记录](output/releases/account-deletion-rollout-20261119.json)。

## 1.0.3（4）历史测试记录（2026-11-19）

消费者 App 新版已连接正式 `client-api` 打包，包含首页、套餐、服务详情、购物车改版及新 HourX 图标。详情页先展示服务内容，点击预约或加购后打开规格面板；保留既有报价、VAT、预约及结算流程。共享 Flutter 源码用于 Android 与 iOS，默认英语。

- **Android**：1.0.3（4）已于 11 月 19 日 21:11（北京时间）面向原内部测试轨道发布，原测试名单未改；当前 Play 标注“尚未审核”。[参与测试](https://play.google.com/apps/internaltest/4699869112995121966) · [发布记录](output/releases/hourx-home-1.0.3-4-play-publication.json)。
- **iOS**：1.0.3（4）已完成正式签名、上传及 Apple 处理，加入原外部测试组 **HourX Team Beta**，现有 11 名测试员、2 个构建。新版已提交 Beta 审核，当前为“正在等待审核”，自动通知保持开启；通过审核后才能进行新版外部测试。旧版 1.0.2（3）仍为“正在测试”。[新版 TestFlight 记录](output/releases/ios-testflight-release-1.0.3-4-20261119.json)。

已通过 396 项全量测试、最后图片加载收尾的 37 项定向检查及静态分析。两端正式产物的包名、版本、签名、生产接口与新图标均核验通过；Android 16 KB 兼容、iOS Store profile 与隐私清单通过检查。依赖锁未升级。此轮仅分发测试版本，未公开上架 App Store 或 Google Play 正式轨道。

[新版 Android AAB](output/releases/hourx-home-1.0.3-4-production.aab) · [实际上传 iOS IPA](output/releases/hourx-home-ios-1.0.3-4-uploaded.ipa) · [Android 发布证明](output/releases/hourx-home-1.0.3-4-play-published.png) · [iOS 审核状态](output/releases/ios-testflight-1.0.3-4-waiting-review-20261119.png)。

## 1.0.2（3）历史发布与测试记录

消费者 iOS 1.0.2（3）已通过 Xcode Release 归档验证，连接正式 client-api 与既有 Stripe live 配置。Bundle ID 已对齐 App Store Connect 中实际注册的 `com.hourxhome.customer`，Apple ID `6836334860`，团队 `M4AT9B8867`。修复 SwiftPM 插件集成、iPad 方向、显示名和 iOS 图标/启动页，使用官网既有品牌标志。

当前 iOS **1.0.2（3）已通过 Beta 审核，可进行 TestFlight 外部测试**。已实时核对外部组 **HourX Team Beta**：9 名测试员、1 个构建，构建显示绿色“正在测试”（Testing）。Xcode 27.2 已登录用户的 QQ Apple 账户并使用公司团队 `M4AT9B8867`；普通导入 Apple WWDR G3 中间证书补齐证书链。iOS 27.2 SDK 可用，最低 iOS 15，依赖锁未升级，隐私清单已实际入包。

原 8 名测试员保留，本次新增 1 名测试员，新增账号显示“已邀请”，外组总计 9 人。测试员可在 iPhone 上通过 Apple 邀请邮件进入 TestFlight 接受邀请并安装；自动通知保持开启，实际安装仍待验证。此次为 TestFlight 外部测试，尚未公开上架 App Store。

[TestFlight 当前状态](output/releases/ios-testflight-tester-update-20261119.json) · [实际上传 IPA](output/releases/hourx-home-ios-1.0.2-3-uploaded.ipa) · [签名及检查记录](output/releases/hourx-home-ios-1.0.2-3-production-build.json) · [上传结果](output/releases/hourx-home-ios-1.0.2-3-upload/result.json)。交付编号 `309e98a3-fe6e-4f97-937b-e79fab5be31c`。真机安装、定位、文件选择和支付流程仍待验收；Android 内部测试状态不变。

此前 Android 内部测试为 **1.0.2（3）**（2026-11-18 发布），连接正式服务并沿用八人测试名单。
[参与测试](https://play.google.com/apps/internaltest/4699869112995121966) · [发布及功能同步记录](docs/c-client-parity-and-testing.md)。

迪拜到家服务的 C 端应用，使用 Flutter 与 GetX，同时支持 Android 和 iOS。

## 运行

本机 Flutter SDK 放在 `~/development/flutter`。终端里需要能找到 `flutter`：

```bash
export PATH="$HOME/development/flutter/bin:$PATH"
export FLUTTER_STORAGE_BASE_URL="https://storage.flutter-io.cn"
export PUB_HOSTED_URL="https://pub.flutter-io.cn"
```

```bash
flutter pub get
flutter run
```

Android 需要已安装的 Android SDK。iOS 需要完整的 Xcode，并把开发者目录指过去：

```bash
sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
```

接口默认指向 `https://www.hourxhome.com/client-api`。本地或测试环境可以改：

```bash
flutter run --dart-define=API_BASE_URL=https://example.com/client-api
```

## 原生地图

地址页使用原生 Google Maps 显示和调整图钉，并通过 Google Places 提供阿联酋地址联想。每个平台的构建密钥需允许对应的 Maps SDK 和 Places API (New)。

- Android 构建用 `--dart-define=GOOGLE_MAPS_ANDROID_API_KEY=…`。在 Google Cloud 中限制密钥使用范围为 `com.hourxportal.home` 及构建签名的 SHA-1 指纹。
- iOS 本地创建 `ios/Flutter/GoogleMaps.xcconfig`，写入 `GOOGLE_MAPS_IOS_API_KEY = …`。在 Google Cloud 中将密钥限制到 App 的 Bundle ID，并允许 Maps SDK for iOS 和 Places API (New)。原生地址搜索使用 GooglePlaces 9.4.1，以兼容 iOS 15。iOS 构建使用 `BYPASS_PERMISSION_LOCATION_ALWAYS=1`，只请求使用 App 时的定位权限。

Places 不可用时，点按搜索会回退到系统地址解析。也可使用当前位置或手动填写地址。

## 原生支付

订单付款和保存银行卡使用 Stripe PaymentSheet。App 从 Stripe 复核当前付款或绑卡意图成功后才返回成功页。已保存银行卡通过新接口 `/client/payment/mobile-customer-session` 获取，只会显示已授权用于后续结账的卡。旧后端可完成新卡支付。

Android 钱包按设备条件由 Stripe 显示。HourX Home iOS（`com.hourxhome.customer`）使用 Apple Pay 商户 `merchant.com.hourxhome.customer`。Apple Developer 中的 App ID 需关联该商户，Stripe 账户需持有同一商户的 Apple Pay 付款处理证书。绑定后使用新的签名描述文件。

在构建机的 `ios/Flutter/ApplePay.xcconfig` 写入商户 ID。

```xcconfig
HOURX_APPLE_PAY_MERCHANT_ID = merchant.com.hourxhome.customer
```

iOS 打包时同时传入 `--dart-define=STRIPE_APPLE_MERCHANT_ID=merchant.com.hourxhome.customer`。独立启用 Apple Pay 时使用 `Runner/ApplePay.entitlements`，同时启用推送时按下节使用合并的权限文件。导出 IPA 后检查实际签名的 `com.apple.developer.in-app-payments` 包含该商户，并核对 `aps-environment`。使用 Stripe 测试环境在真机验证钱包、银行卡及 3DS。

## 预约推送

HourX Home 通过 Firebase Cloud Messaging 向 Android 和 iOS 发送预约、上门、付款及退款更新。预约通知在登录后默认开启，首次使用时由系统请求通知权限；客户可在「账户 → 通知设置」关闭，App 会记住选择。关闭设置、退出登录或切换账号时，App 会撤销后台登记并让 Firebase 失效该令牌。点击通知后，App 会先向服务端核验订单归属，再打开对应详情。

在同一个 Firebase 项目中注册 Android `com.hourxportal.home` 和 iOS `com.hourxhome.customer`。使用 Firebase 提供的公开客户端配置构建，服务账号凭据和 APNs 私钥留在服务端及 Firebase 控制台。

```sh
flutter build apk --debug \
  --dart-define=HOURX_FCM_PROJECT_ID=your-firebase-project \
  --dart-define=HOURX_FCM_SENDER_ID=your-project-number \
  --dart-define=HOURX_FCM_ANDROID_APP_ID=your-android-app-id \
  --dart-define=HOURX_FCM_ANDROID_API_KEY=your-android-api-key
```

iOS 构建传入相同的 `HOURX_FCM_PROJECT_ID`、`HOURX_FCM_SENDER_ID`，以及 `HOURX_FCM_IOS_APP_ID` 和 `HOURX_FCM_IOS_API_KEY`。在 Apple Developer 为该 Bundle ID 启用 Push Notifications，更新签名描述文件，然后将 APNs 身份验证密钥上传到 Firebase。构建机创建 `ios/Flutter/PushNotifications.xcconfig` 并填入与描述文件一致的环境，开发构建使用 `development`，TestFlight 和 App Store 使用 `production`。

```xcconfig
HOURX_PUSH_APNS_ENVIRONMENT = development
CODE_SIGN_ENTITLEMENTS = Runner/PushNotifications.entitlements
```

同时启用 Apple Pay 时，将上面的 `CODE_SIGN_ENTITLEMENTS` 改为 `Runner/ApplePayAndPush.entitlements`，并保留 Apple Pay 配置中的商户 ID。缺少客户端配置时，「通知设置」显示预约通知不可用，订单仍可在 App 内查看。

在已接入同一 Firebase 项目的测试后端，用带 Google Play 服务的 Android 设备和已签名的 iOS 真机验证。分别覆盖首次允许与拒绝、切到后台、锁屏接收、冷启动点击、点击套餐上门记录，以及退出后同一台设备登录另一账户的行为。发送方采用可由系统展示的 `notification` 与包含路由信息的 `data`，Android 通知渠道为 `hourx_order_updates`。

## 结构

服务条款、隐私政策、数据删除说明和帮助均用 Flutter 页面展示。从网页项目更新政策或 FAQ 时，同步 `assets/support-content.json`，其正文分别来自 `src/modules/client/constants/legal.ts` 和 `src/modules/client/data/faq.ts`。

`lib/features` 按首页、服务、套餐、预约、订单、账户拆开。底部四个分页用 `IndexedStack` 保留已打开的页面。列表用 builder，搜索做了短延迟，避免每次按键都重绘整页。

服务和套餐目录、登录、注册、购物车及订单均对接现有 C 端接口；首页按需加载轻量目录，预约与支付结果以服务器状态为准。
