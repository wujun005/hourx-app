# C 端功能同步与 App 测试交付

## 当前内部测试：1.0.2（3）

2026-11-18 22:08 Asia/Shanghai，已将最新网页同步源码编译成正式签名 AAB，并发布至 Google Play **内部测试**；后台显示「已面向内部测试人员发布」，尚未审核。继续选中原「HourX 团队内部测试」8 人名单，未修改成员。使用正式 `https://www.hourxhome.com/client-api` 与既有 Stripe live 配置；真实业务会进入正式服务。

[发布详情](https://play.google.com/console/u/0/developers/5968975230757788843/app/4975747234557032404/tracks/4699869112995121966/releases/3/details) · [测试人员参与链接](https://play.google.com/apps/internaltest/4699869112995121966)。测试人员用原名单中的同一 Google 账号从 Google Play 更新，发布弹窗提示通常 1 小时内可见，也可能更久。设备支持范围无减少；Play 估算新安装 10.7 MB、更新 2.13 MB，不是手机实测。

AAB：`output/releases/hourx-home-1.0.2-3-production.aab`。包名 `com.hourxportal.home`；最低 SDK 24、目标 SDK 36；三种 ABI、原上传签名、非调试、16 KB 对齐及 bundletool 校验通过。静态检查和 375 项测试通过。构建记录、发布截图与状态证明保存于 `output/releases/` 同一文件名前缀。本轮未部署网站或发布 iOS/TestFlight；下方未上传/仅调试包的描述是本次发布前的验证历史。

## 2026-11-18 网页增量同步

重新对照当前 Vue 工作区（包含未提交修改）补齐消费者 App；供应商 App 的权限及 H5 承接范围另见 `hourx-supplier-app/docs/supplier-h5-parity-2026-11-08.md`。

- **验证码与邮箱指引**：登录、注册、找回密码保留业务错误码，识别 `WHATSAPP_UNREACHABLE_PREFER_EMAIL` 以及成功响应的 `preferEmail/hintEn/hintZh`。登录和找回密码提供“改用邮箱”；清除旧验证码但保留密码，忽略已切换收件人的迟到响应，不自动填写未知邮箱。
- **公开入驻为公司申请**：与当前 C/H5 相同，只展示公司入驻表单，固定 `supplierType=1`；公司名称、有效营业执照及联系人仍必填。既有供应商个人账号的工作台不受此公开入口调整影响。
- **VAT 证书**：有 `vatTrn` 时必须上传 `vatTrnFile`；使用现有 `/client/file/upload` 的 multipart `file`，支持最多 20 个 PDF/JPG/PNG、每个不超过 20 MB。展示原文件名并可移除，未填写税号时提交 `vatTrnFile:null`。上传期间禁止提交；逐个流式上传，不一次读取所有文件，已上传成功的文件在后续文件失败后仍保留。仅上传请求的发送/接收超时调整为 180/60 秒，不延长普通接口超时。
- **规格及附加项价格**：按 `specTypePriced` 与规格选项 `price` 展示加价，Includes 中显示计价规格和附加服务价目及单位。缺价不冒充零元；下单金额继续由服务端 SKU/订单报价确定，不在客户端重复加价。
- **英文、中文与阿拉伯语**：新增文案补齐，保留原生 RTL 与字号适配。网页 Meta Pixel 属于营销集成，需要单独的原生 SDK/归因配置，未把网页脚本注入 App。平台评论、派单总览及研发配置不属于消费者或供应商功能。

验证：`flutter analyze --no-pub` 无问题；`flutter test --no-pub` **375 项通过**。覆盖验证码渠道、旧响应隔离、规格价目、公司申请载荷、VAT 流式上传与交互、预约、订单追加、购物车及支付回归。既有性能用例确认已登录冷首页业务 GET 仍为分类与套餐 2 次，未增加全商品、购物车、地址或订单首屏请求；回切购物车、订单的缓存与延迟加载测试保持通过。这些是离线测试，不等同于实测网络耗时或真机帧率。

Android ARM64 调试 APK 已编译通过（`flutter build apk --debug --target-platform android-arm64 --no-pub`），日志 `/tmp/hourx-home-web-sync-android.log`。这不是发布 AAB，也未对 iOS 构建作验证。

日志：`/tmp/hourx-home-web-sync-analyze.log`、`/tmp/hourx-home-web-sync-tests.log`。本轮未部署网站、上传 Google Play 或修改线上业务数据；实际验证码投递、证书上传和供应商权限仍需真实测试环境联调。下文 11 月 5 日及更早的发布记录为历史，不能据此认定这些新增代码已经到达测试人员设备。

更新：2026-11-05。Flutter：`hourx-app`。对照来源：`OasiAart-interiors-LLC` 当前工作区的 `src/modules/client` 与 `src/modules/h5`，包括截至 11 月 4 日的消费者页面改动。Vue 工作区未被本轮修改。

## 当前内部测试发布：1.0.1（2）

2026-11-05 00:25（北京时间），Google Play 内部测试轨道已发布 `1.0.1 (2) · 套餐改版与性能优化`，状态为「已面向内部测试人员发布」，尚未审核。测试人员继续使用原参与链接；沿用八人名单，本次未修改测试人员。这是内部测试发布，尚未公开正式上架。

此版包含 11 月 4 日的真实套餐界面与购买复核改版、企业/个人服务商申请同步，以及首页轻量请求、分类按需加载和短期缓存优化。显式使用正式接口 `https://www.hourxhome.com/client-api`，保留正式 Stripe 配置；真实下单、预约和支付会进入正式服务流程。

发布预览无阻塞项，支持的手机和平板设备范围未减少；Google Play 估算新安装下载 10.6 MB、更新下载 1.95 MB，均为后台估算，非手机实测。Android/iOS 真机性能、实际下载安装、订单及支付联调仍未完成；服务端性能与入驻接口仍按后文所列事项验收。

- [Google Play 此次发布详情](https://play.google.com/console/u/0/developers/5968975230757788843/app/4975747234557032404/tracks/4699869112995121966/releases/2/details)。
- 构建记录：`output/releases/hourx-home-1.0.1-2-production-build.json`；持久化发布说明：`output/releases/hourx-home-1.0.1-2-production-notes.txt`。
- 发布截图：`/Users/join/.local/share/hourx/testing/play-internal-release-1.0.1-2-published.png`；测试名单截图：`/Users/join/.local/share/hourx/testing/play-internal-testers-1.0.1-2-eight.png`。
- 本次发布后已复核「HourX 团队内部测试」选中、8 人，保存按钮禁用表示无待保存改动；原参与链接不变，「复制链接」按钮可用，未修改名单。

## 对齐范围

| C/H5 功能 | Flutter 对应实现与本轮变化 |
| --- | --- |
| 首页、服务分类、搜索 | 公共分类与套餐目录、服务器搜索、加载错误重试；按真实分类 metadata/status 解析；移除 C 端已停用的专属优惠请求。保留已选地址、最近预约和再次预约。 |
| 商品详情 | 图片、实际业务标签、服务/包含项目/须知/评价内容标签页；规格备注、附加项多种价格结构、任意有效数量；缺价显示咨询，不显示虚构的零元。 |
| 服务预约 | 游客先配置，最终提交再登录；实际 SKU 复核、变价重新确认、日期/时段、地址和附加说明、政策入口、支付与失败重试。日历使用迪拜日期。 |
| 套餐列表与详情 | 游客公开浏览，真实图片和富文本、有效期、折扣、每次价和包含服务；通过实际规格 ID/值集合合并共享选项，也可分开选择；不允许不可行的 SKU 组合。 |
| 套餐加入购物车、直接购买 | 对接 `/client/cart/add` 的 `packageId/packageSelections` 和 `/client/order/placePackage`；实际 `/client/package/price` 报价复核，创建后核对已购订单快照。 |
| 套餐首次预约 | 从实际 `packageSnapshot` 核验订单、套餐、全部已购服务及 SKU；每项服务各预约一次，时段必须同时适用于所有服务；不再用单个“首次服务”替代整个套餐。 |
| 套餐后续预约 | 按服务的实时剩余次数选择全部可预约项目；查询各 SPU 时段交集；已有锁定地址分别沿用。全部锁定时只提交订单编号、日期和时段，不获取或发送共享地址/联系人。混合情况下新地址仅用于未锁定服务。 |
| 购物车 | 普通服务与套餐条目、混合结算、删除和选择；普通服务修改时读取真实条目，保留地址、备注、日期和时段。选中条目失效时要求重新确认，不静默改成部分结算。 |
| 登录、注册、找回密码 | 保留真实密码/验证码登录及现有注册契约；新增实际密码重置流程；手机号和验证码接受阿拉伯/波斯数字。 |
| 账户与地址 | 个人资料、地址新增/编辑/删除与定位、密码管理；响应按账号隔离，退出后不显示旧资料。 |
| 银行卡与支付 | 显式保存与再次展示授权、设默认卡、删除确认、专用 SetupIntent 状态提示；支付卡与钱包入口按真实能力显示，保留 Intent 结果核验，不凭返回 URL 显示付款成功。 |
| 订单 | 服务器关键词搜索、类型筛选、分页隔离、真实详情和账单、套餐服务次数及逐次履约记录、改期、取消/退款预览与操作。 |
| 服务评价 | 主动选择 1–5 星、反馈标签或文字、500 字限制；失败保留草稿，重复点击不重复提交。 |
| 客服、合作与法律内容 | WhatsApp、邮件、FAQ、条款、隐私与数据删除入口；原生服务商申请按当前有效 C/H5 表单字段与校验同步。法律正文使用官网链接。 |
| 语言 | 保留中、英、阿三语和 RTL；新文案同步三份键集。远程内容优先使用对应语言，缺失时回退后端已有英文。 |

“功能已对齐”表示客户端实现和离线契约测试完成，不代表服务器履约、短信、Stripe 支付回调、钱包或真机定位已联调通过。测试用付款标记页不作为消费者付款功能发布。

## 已核实的 Google Play 应用

- 开发者：HOURX PORTAL CO. L.L.C S.O.C，组织账号。
- 应用：HourX Home。
- Android 包名：`com.hourxportal.home`。本轮已把 Android 原生配置与 Kotlin Activity 对齐此包名；iOS 标识未按 Google Play 的包名擅自修改。
- 开发者 ID：`5968975230757788843`；应用 ID：`4975747234557032404`。
- 内部测试轨道有效，当前版本为上文的 `1.0.1 (2)`。历史版本 `1.0.0 (1) · C端功能同步内测` 于 2026-10-31 22:57 发布，当时状态为「已面向内部测试人员发布」，尚未审核。
- 已保存并选中「HourX 团队内部测试」名单，当前共 8 个用户。2026-10-31 追加 1 人后为 7 人，2026-11-01 再追加 1 人后为 8 人；不将邮箱名单写进源码或公开文档。
- 历史 `1.0.0 (1)` 发布预览估算新安装下载大小为 10.5 MB，对应包含多种架构的 61.1 MB AAB；最新版本的大小见上文。
- 原发布已核实参与链接的「复制链接」按钮启用、测试名单选中且为 8 人。审核前商店可能暂时显示 `com.hourxportal.home (unreviewed)`，安装时核对包名。

## 让 Android 测试人员开始安装

1. 测试人员在 Android 手机登录已加入名单的 Google 账号。企业邮箱也必须能够登录对应 Google/Workspace 账号，单纯可收邮件并不等于 Google 账号。
2. 打开[参与内部测试](https://play.google.com/apps/internaltest/4699869112995121966)，确认浏览器登录的是名单中的同一账号，按页面提示加入测试。
3. 从参与页面进入 Google Play 安装；之后通过 Google Play 获取内测更新。审核前可能显示上述临时应用名称，核对包名 `com.hourxportal.home`。
4. 如果刚发布后暂时看不到应用，先等待 Google 处理，再核对账号和链接。发布确认弹窗提示更改通常在 1 小时内显示，有时可能更久；不承诺所有设备即时可安装。

后续维护：新增测试人员后在「测试用户数量」保存名单；新版本使用上传密钥签名并递增版本代码，上传 AAB、核对发布说明，再预览并发布到内部测试。涉及新协议时由账号负责人确认条款。

Google 官方建议从最多 100 人的内部测试开始；尚未完成全部商品详情配置时也可准备内部测试。首次测试链接可用性以后台状态及 Google 处理时间为准，不承诺即时生效。

官方说明：[设置内部测试](https://support.google.com/googleplay/android-developer/answer/9845334?hl=zh-Hans)、[Flutter Android 发布与签名](https://docs.flutter.dev/deployment/android)。

## 本地构建与签名

当前发布产物为 `output/releases/hourx-home-1.0.1-2-production.aab`，61,422,968 字节（约 61.4 MB），SHA-256 为 `7915655413b191d63f031b011d0def2b3b42ef766e5958205ce18fc1d53d4aec`。版本 `1.0.1`、版本代码 `2`，最低 SDK 24，目标/编译 SDK 36，包含 `arm64-v8a`、`armeabi-v7a`、`x86_64`。采用正式上传签名，`debuggable=false`；`bundletool validate`、清单解析与 JAR 签名校验通过，上传证书与上一版相同，未嵌入密钥文件。

构建命令：`flutter build appbundle --release --build-name=1.0.1 --build-number=2 --dart-define=API_BASE_URL=https://www.hourxhome.com/client-api`。工具版本为 Flutter 3.47.7、Dart 3.13.5、OpenJDK 17.0.18。完整清单、哈希及验证记录保存在同目录的 `hourx-home-1.0.1-2-production-manifest.xml` 与 `hourx-home-1.0.1-2-production-build.json`。

构建默认执行依赖解析，托管源记录切换到已配置的 `pub.flutter-io.cn`；实际版本变化为 `crypto 3.0.7→3.0.8`、`flutter_svg 2.3.0→2.3.2`、`jni 1.1.0→1.1.2`、`vector_graphics 1.2.4→1.2.6`、`vector_graphics_compiler 1.3.2→1.3.4`、`vector_math 2.4.3→2.4.4`。因此在当前解析依赖上重新执行 `flutter analyze --no-pub`（无问题）与 `flutter test --no-pub`（339 项通过），日志为 `/tmp/hourx-release-current-deps-analyze.log` 和 `/tmp/hourx-release-current-deps-tests.log`。这次检查使用与此前测试相同的 Flutter/Dart SDK，未继续升级依赖。

### 2026-10-31 首次构建与签名历史

- SDK 安装位置：`/Users/join/development/android-sdk`；本轮按用户确认安装 Android 36、构建工具、平台工具和 Flutter 所需 NDK。
- `android/key.properties.example` 为模板；真实 `key.properties` 已在 Git 忽略名单内。发行构建缺少真实上传签名时直接失败，不退回 debug 签名。
- 新上传密钥保存在本机私有目录 `/Users/join/.local/share/hourx/signing/`；不要将密钥及真实密码提交、上传到 Play 的文件选择器或发给测试人员。账号负责人应独立保管密钥及密码备份。
- 构建命令：`flutter build appbundle --release --build-number=<未使用的版本代码>`。
- 当时生成的最终签名包已备份为 `output/releases/hourx-home-1.0.0-1-production.aab`，大小 61.1 MB（61,069,570 字节）；最终增量构建日志为 `/tmp/hourx-aab-final-build.log`。标准构建输出路径现已被新版产物替换。
- 包名 `com.hourxportal.home`；版本 `1.0.0`、版本代码 `1`；最低 Android SDK 24，目标/编译 SDK 36；包含 `armeabi-v7a`、`arm64-v8a`、`x86_64` 三种架构。
- 最终 AAB 的 SHA-256：`900d98b4ce719c918ecf373121d74eaab20322138ee0885b6276e27b9f0b0b9f`。此产物包含官网 HourX 图标及原生名称 `HourX Home`。

## 首轮测试注意的实际环境

默认编译配置连接当前官网 C 端接口和正式 Stripe 发布密钥，内部测试身份本身不会把 Stripe 切换成沙箱。只做浏览不产生预约；提交订单、预约、银行卡操作与付款会进入当前服务器流程。支付、3DS、失败重试、退款和钱包应另用明确的测试环境与 Stripe 测试配置联调。

优先验收：普通服务配置到支付；套餐共享/独立规格、购物车和直接结算；全部服务首次预约；不同锁定地址的后续预约；过期/无共同时间/旧账号响应；银行卡授权与默认卡；订单搜索、分页、取消/改期/评价；Android 定位和三语大字号。需要后端进一步支持的报价原子锁、幂等和推送等，继续见 `consumer-experience-backend.md`。

## 2026-10-31 首次发布验证历史

- `flutter analyze --no-pub`：无问题。
- `flutter test --no-pub`：271 项全部通过。包括首次/后续套餐共同时间、锁地址隐私、过期/状态/订单身份校验、短信数字输入、支付结果、购物车与分页账号隔离。
- Android AAB：最终发布构建成功；`jarsigner -verify` 返回“jar 已验证”；Google `bundletool validate` 与 `dump manifest` 均成功，清单已核对上述包名、版本和 SDK。签名日志为 `/tmp/hourx-aab-final-signature.log`，清单为 `/tmp/hourx-release-manifest.xml`。
- Google Play：最终 AAB 已发布至内部测试，后台确认「已面向内部测试人员发布」；八人名单已保存并选中，参与链接复制按钮已启用。发布状态和名单已复核，Android 实际下载安装、iOS 构建与 Android/iOS 真机联调未在本轮完成。


## 2026-11-04 视觉与套餐体验更新（本地代码）

- 全局采用柔暖中性底色、原有海军蓝/青绿色、统一卡片与按钮层级；按钮及选项允许大字号自然增高。首页地址、搜索、分类、套餐推荐和底部导航同步更新。
- 套餐目录新增真实分类筛选、图片卡、服务项/上门次数/有效期及实际原价省额；未知字段隐藏，不补造折扣或服务承诺。兼容目录 `spus` 与详情 `items` 元数据，上门次数继续使用最长服务次数规则。
- 详情按包含服务、规格配置、报价分层，服务范围与预约须知可展开；支持统一或分别配置，每次选择仍使用真实 SKU 与服务端报价。底部显示含税金额、加入购物车和复核入口。
- 复核面板拆分实际服务配置与税费，继续/取消固定在底部；保留变价再次确认、旧账号隔离、重试复用订单等交易保护。目录新增明确加载、空状态、错误重试与下拉刷新。
- 图像参考使用内置 image_gen；工具未提供 `image2.5` 模型选择参数，不声称指定了该模型。设计参考与完整提示词：`design/hourx-ui-v3-packages/01-home-packages-concept.png`、`01-concept-prompt.txt`。生成图只用作设计参考，实际页面由 Flutter 控件实现，图片/服务内容以真实接口为准。
- 实际 Flutter 预览位于 `output/ui-preview/`：`home.png`、`packages-v3.png`、`package-detail-v3.png`、`package-detail-v3-zh.png`、`package-detail-v3-ar.png`、`package-options-redesign.png`、`package-review-redesign.png`。预览包含离线测试数据与本地图片，不是已发布商店截图。
- 最终 `flutter analyze --no-pub` 无问题；`flutter test --no-pub` 292 项通过。套餐专项覆盖 320px、三语、1.4/2.0 倍字号、分类/错误重试、共享/独立规格的精确 SKU 报价，以及复核取消与失败重试契约。
- 11 月 4 日代码修改阶段未上传新版本；这些视觉改动现已随 11 月 5 日的 `1.0.1 (2)` 发布至内部测试，八人名单未更改。视觉改动不需要新增后端接口；后台缺少的套餐服务图/描述/规格内容仍需运营补齐，其他后端依赖继续见 `consumer-experience-backend.md`。


## 2026-11-04 最新 H5 功能核查与性能更新

对照当前工作区（含未提交修改），本轮补齐企业/个人服务商入驻、按类型字段/生日校验与载荷隔离，普通服务和套餐统一处理数值零失效 SKU；已对应的搜索、套餐/普通预约、购物车、订单/退款/评价等原生链路保留。服务商后端支持仍需实际联调，源码对应不代表真实短信、支付或服务履约已验收。

首页从首帧前全目录展开改成首帧后轻导航和套餐展示；7 分类样例公开业务 GET 从 9 减至 2，不含认证与统计。商品分类按访问加载，All 并发扫描 3 且逐类发布；公开展示采用按账号/语言隔离、在途合并与有上限的短期内存，私有 Tab 按激活刷新并支持快速回访。首页套餐/分类分区独立监听，避免异步结果不更新和整页无谓重建；搜索入口不再清空并恢复关键词引发全目录请求。

超过 64 规格组合时仅对选中项实时报价，不再枚举全笛卡尔积；64 以内保留完整过滤但扫描失败时不把未知当不可售。若要大组合也立即完整过滤失效选项，需要服务端 SKU 矩阵，这一点与 H5 穷举算法有明确性能取舍。提交前报价/可约时段/地址仍新查，交易条件不使用展示缓存。

详细优先级、建议 DTO/路由、真实网络抽样、缓存失效与真机验收方案见 `consumer-experience-backend.md` 的 2026-11-04 章节；差异核查见 `h5-parity-audit-20261104.txt`，机器可读样本见 `output/performance/20261104-baseline.json`。11 月 4 日代码修改阶段未发布新版本；这些改动现已随 11 月 5 日的 `1.0.1 (2)` 发布，测试名单未更改。

本轮最终验证：`flutter analyze --no-pub` 无问题；`flutter test --no-pub` 339 项全部通过（日志 `/tmp/hourx-performance-final-test.log`）。覆盖新旧 SKU/报价/购物车/套餐/预约确认/私有导航/跨账号语言/分页与错误重试，以及最新个人入驻。当前仅检测到 macOS 与 Chrome，没有连接 Android/iOS 真机；未宣称已完成手机 profile 帧率验收。
