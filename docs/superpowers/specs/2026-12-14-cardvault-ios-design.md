# CardVault（卡册）— 个人离线 iOS 银行卡收藏与月度消费统计设计文档

**日期**：2026-12-14  
**目标平台**：iOS 17.0+（通过 SideStore 免费 Apple ID 侧载自用）  
**构建方式**：Windows 本地开发 SwiftUI 源码 + XcodeGen + GitHub Actions（`macos-latest`）自动构建未签名 `.ipa`

---

## 1. 背景与目标（Intent & Why）

用户是一名「卡收藏家」，名下拥有多家银行的大量**储蓄卡**与**信用卡**。市面上现有的卡包或信用卡管理 App 要么过度简化（缺乏卡面展示），要么闭源收费/带广告/强制联网上传敏感金融数据，而在开源社区中也缺乏贴合国内银行卡与信用卡管理习惯的原生 iOS 应用。

本应用旨在成为一款**100% 离线、无联网、零追踪、高颜值**的个人 iOS 实体卡册与月度消费梳理工具，让用户可以：
1. 像翻看实体卡册一样收藏、分组查看各家银行的储蓄卡与信用卡（含精美卡面与完整基础信息）。
2. 通过**系统相册截图离线 OCR 识别**，低摩擦地录入每张卡的消费记录（同时兼容手动单笔录入与按月汇总补录）。
3. 清晰梳理并统计**每个月、每张卡**的消费总额与明细，并辅助管理信用卡的账单日、还款日、免息期与年费刷卡进度。

---

## 2. 目标、非目标与底线（Goals / Non-Goals / Anti-Goals）

### Goals（目标）
- **卡片收藏与展示**：支持储蓄卡（Debit）与信用卡（Credit），按银行/卡种分组与搜索；每张卡拥有逼真的实体卡面（内置国内主流银行渐变主题，或从相册自选卡面照片裁切为标准 `1.586:1` 比例），支持展示卡组织标识（银联 / Visa / Mastercard / Amex / JCB）。
- **基础信息与隐私保护**：记录银行名、卡片昵称、卡种、卡号后四位与有效期（列表与卡面展示）、开户行、固定额度与临时额度（含临额到期日）、账单日、还款日、年费与免年费刷卡目标次数、备注；**敏感字段（完整卡号、CVV、密码备注）加密存放于 iOS Keychain**；支持一键复制卡号与 Face ID / Touch ID（支持系统锁屏密码兜底）解锁。
- **离线截图 OCR 录入**：使用 iOS 原生 `Vision` 框架（`zh-Hans` + `en-US`）完全离线识别相册截图中的单笔支付记录或账单明细列表（适配微信、支付宝、云闪付及主流银行 App 账单常见排版），展示可编辑的待确认清单，用户选择归属卡片、微调金额/日期/商户后一键批量入账。
- **月度按卡消费统计**：按自然月或账单周期统计总消费、每张卡的月度消费额与笔数、各银行汇总、卡下交易明细列表；提供信用卡「今日刷哪张最划算（免息期排行）」与年费达标进度条。
- **本地还款提醒**：基于 `UserNotifications` 在还款日前指定天数推送本地提醒。
- **侧载防丢备份**：支持通过 iOS「文件」App（`fileExporter` / `fileImporter`）一键导出与恢复完整备份包（JSON + 自定义卡面图片，可选不包含敏感卡号/CVV 或以用户口令加密导出），避免 SideStore 签名过期或重装导致数据丢失。

### Non-Goals（非目标）
- 不接入任何银行开放 API、不自动抓取短信/邮件、不联网同步云端服务器。
- 不接入任何第三方大模型 API（严格保持 100% 离线，无网络请求）。
- 不做复杂的复式记账（如借贷平衡表、投资组合、多币种实时汇率抓取）；仅聚焦于**银行卡维度的消费与账单统计**（多币种可由用户手填折算人民币金额或备注原币种）。
- 不做系统 Share Extension（分享扩展）与桌面小组件（Widget），以节省免费 Apple ID 的 App ID 配额并规避 SideStore 下 App Groups 签名兼容性问题。

### Anti-Goals（底线）
- **绝不向任何外部服务器发送网络请求**（不申请或使用网络上传逻辑，Info.plist 不引入多余追踪权限）。
- **绝不明文将完整卡号、CVV、密码备注存入未加密的普通数据库字段**（必须隔离至 Keychain）。
- **绝不引入需要付费 Apple Developer 账号的 Entitlements**（禁止 iCloud CloudKit、Push Notifications、App Groups、Apple Pay、Keychain Sharing Group）。

---

## 3. 技术约束（Constraints）

- **部署目标**：iOS 17.0+（原生支持 `SwiftData`、`PhotosPicker`、`Observable` 宏、`Charts` 框架）。
- **签名环境**：免费 Apple ID + SideStore 侧载，单 Target（仅占 1 个 App ID），无付费 Entitlements。
- **依赖策略**：**零第三方 SPM/CocoaPods 依赖**，全部使用 Apple 原生框架（`SwiftUI`、`SwiftData`、`Vision`、`PhotosUI`、`LocalAuthentication`、`Security`、`UserNotifications`、`Charts`、`CryptoKit`），确保 GitHub Actions 云端打包快速、零外部拉取故障。
- **构建产物**：Windows 环境下通过 XcodeGen（`project.yml`）定义工程，GitHub Actions（`macos-latest`）执行 `xcodebuild CODE_SIGNING_ALLOWED=NO` 打包生成未签名 `CardVault.ipa` 并输出为 Workflow Artifact（打 tag 时自动发布 GitHub Release）。

---

## 4. 架构方案对比（Approaches）

在开始设计前，评估了两种针对 SideStore 侧载的 iOS 构建架构：

1. **方案 A：纯 SwiftUI 原生单 Target 应用（已选定）**
   - 仅包含主 App Target，在 App 内通过「截图记账」入口调用 `PhotosPicker` 选取截图进行离线 Vision OCR。
   - **取舍**：只占 1 个 App ID，不依赖 App Groups，免费签名 100% 稳定、零第三方依赖；代价是截完图后需要切回 App 点一下选图，无法在系统相册的「分享菜单」中直接弹窗识别。
2. **方案 B：SwiftUI 原生 + Share Extension（系统分享扩展）**
   - 增加 Share Extension 以支持截图后直接从系统分享菜单弹窗识别入账。
   - **取舍**：多占 1 个 App ID，且主 App 与扩展共享数据库强依赖 App Groups，在 SideStore 免费证书签名下容易出现共享容器权限或签名失败问题。

**结论**：用户明确选定 **方案 A**，优先保证 SideStore 侧载稳定性、极简构建与隐私安全。

---

## 5. 产品与功能设计（Design）

### 5.1 信息架构与导航（4 Tab + 快捷入口）

采用标准 iOS 4 个底部 Tab，首页顶部常驻醒目的「截图记账」按钮：

```text
[Tab 1: 卡册]          [Tab 2: 统计]          [Tab 3: 还款与免息]     [Tab 4: 设置]
+------------------+   +------------------+   +------------------+   +------------------+
| 卡册   [+卡] [识图]|   | 统计  < 2026年12月 >|   | 还款与免息       |   | 设置             |
| [全部][信用][储蓄] |   | 本月总消费 ¥8,420 |   | 今日最划算(免息期)|   | 面容 ID 锁  [ON] |
| 🔍 搜索银行/卡名  |   | ▓▓▓▓▓ 招行经典白 |   | 1. 招行 50天     |   | 还款提前提醒 3天 |
| +--------------+ |   | ▓▓▓   工行环球旅 |   | 2. 建行 46天     |   | 导出加密备份     |
| | 招商银行 经典白| |   | ▓▓    中行长城   |   | 近期还款倒计时   |   | 导入备份恢复     |
| | **** 8848    | |   |                  |   | 招行 3天后到期   |   | 关于与离线声明   |
| +--------------+ |   | 每张卡明细列表 > |   | 年费刷免进度     |   +------------------+
+------------------+   +------------------+   +------------------+
```

### 5.2 数据模型设计

#### A. 非敏感结构化数据（SwiftData）
1. **`BankCard`**
   - `id: UUID`
   - `bankName: String`（如「招商银行」，提供常见国内 20+ 银行快捷选择 + 自由输入）
   - `cardName: String`（如「经典白金卡」「工资储蓄卡」）
   - `cardType: CardType`（`.credit` 信用卡 / `.debit` 储蓄卡）
   - `network: CardNetwork`（`.unionPay` / `.visa` / `.mastercard` / `.amex` / `.jcb` / `.other`）
   - `lastFourDigits: String`（卡号后 4 位，用于在卡面与列表安全显示）
   - `expiryDisplay: String?`（有效期如 `08/29`，非敏感，直接用于卡面展示，可选）
   - `openingBranch: String`（开户行名称，储蓄卡常用，默认空）
   - `creditLimit: Decimal?`（信用卡固定额度，可选）
   - `temporaryLimit: Decimal?`（信用卡临时额度，可选）
   - `temporaryLimitExpiry: Date?`（临时额度到期日，可选；过期后界面自动提示已失效）
   - `billingDay: Int?`（账单日 1–28，信用卡可选）
   - `dueDay: Int?`（还款日 1–28，或 `dueDaysAfterBilling: Int?` 账单日后 N 天，二选一模式，适配国内不同银行规则）
   - `annualFeeAmount: Decimal?`（年费金额，可选）
   - `annualFeeTargetSwipes: Int?`（免年费需刷卡笔数，如 6 笔/12 笔，可选）
   - `annualFeeCycleStartMonth: Int`（年费统计周期起始月，默认 1 月或开卡月）
   - `themePresetId: String`（内置银行卡面渐变配色预设 ID）
   - `customImageFilename: String?`（存储在 `Documents/CardFaces/` 下的自定义卡面图片文件名）
   - `sortOrder: Int`、`isArchived: Bool`（已归档/销户标记，详见 5.5 节规则）、`notes: String`、`createdAt: Date`
   - `records: [SpendingRecord]`（级联删除）

2. **`SpendingRecord`**
   - `id: UUID`
   - `card: BankCard?`（关联卡片）
   - `amount: Decimal`（正数表示消费支出；退款/入账用 `isRefund: Bool` 标记，统计时自动扣减）
   - `date: Date`（交易日期）
   - `merchant: String`（商户名或摘要，如「星巴克」「12月账单汇总」）
   - `category: SpendingCategory`（餐饮 / 购物 / 出行 / 日用 / 娱乐 / 缴费 / 账单汇总 / 其他）
   - `entrySource: EntrySource`（`.screenshotOCR` / `.manual` / `.monthlySummary`）
   - `swipeCount: Int`（计入免年费刷卡笔数；普通单笔消费固定为 `1`，退款为 `0`，`.monthlySummary` 月度汇总记录允许用户手填对应笔数，默认 `1`）
   - `isRefund: Bool`
   - `notes: String`
   - `createdAt: Date`

#### B. 敏感数据隔离与安全锁（iOS Keychain + LocalAuthentication）
- 新建 `CardSecretPayload`（`fullCardNumber: String?`, `cvv: String?`, `pinOrSecretNote: String?`），以 `card.id.uuidString` 为 key 序列化存入 iOS Keychain（`kSecAttrAccessibleWhenUnlockedThisDeviceOnly`）。
- **应用级隐私锁（默认设计决策）**：设置页开启「面容 ID 锁」后，冷启动与从后台切回前台时自动全屏锁屏（`scenePhase` 监听，后台多任务切换器自动模糊遮挡），验证策略使用 `LAPolicy.deviceOwnerAuthentication`（生物识别失败或未录入时自动回退至 iPhone 锁屏密码）。
- **字段级敏感保护**：无论应用级锁是否开启，在卡片详情页点击「查看 / 复制完整卡号、CVV、密码」或导出包含敏感数据的备份时，均单独触发一次 Face ID / 锁屏密码验证。

### 5.3 卡面视觉系统（Card Face）
- 标准实体卡长宽比 **`1.586 : 1`**（ISO/IEC 7810 ID-1），圆角卡片带柔和阴影与微妙高光边框，支持**卡册网格/堆叠列表视图**切换。
- **内置银行预设**：为工、农、中、建、交、招、邮储、中信、光大、浦发、民生、兴业、平安、广发、华夏、汇丰、花旗等常见银行内置高质感渐变主题色；用户也可自定义双色渐变。
- **自定义卡面照片**：支持从相册挑选实拍卡面或官方卡面图，自动按 `1.586:1` 居中裁切并压缩保存到本地 `Documents/CardFaces/`（控制单张 <= 500KB，避免大量卡片占用过高内存）。

### 5.4 离线截图 OCR 识别流水线
1. **选图**：通过 `PhotosPicker` 支持一次选 1–5 张截图。
2. **离线文字识别**：调用 `VNRecognizeTextRequest`（`recognitionLevel = .accurate`、`recognitionLanguages = ["zh-Hans", "en-US"]`、`usesLanguageCorrection = true`），获取带归一化坐标 `boundingBox` 的文本块列表。
3. **版面分行与规则解析（`ScreenshotBillParser`）**：
   - 按 `boundingBox.midY` 容差聚合成视觉「行」，行内按 `minX` 排序，解决银行账单「左侧商户日期 + 右侧金额」的分栏排版问题。
   - **过滤干扰项**：忽略状态栏时间（如 `15:09`）、电量、以及包含「余额」「可用额度」「信用额度」「总资产」「积分」「卡号」等关键字所在行的数字，避免误当成消费金额。
   - **提取字段**：
     - 金额：匹配 `[-+¥￥]?\s*\d{1,3}(,\d{3})*(\.\d{2})` 或带 `元` 的数值；识别 `+` 或「退款/退货/还款」标记为退款/忽略项。
     - 日期：匹配 `YYYY-MM-DD`、`YYYY/MM/DD`、`MM-DD`、`MM月DD日`、`今天/昨天`（缺年份默认当年，跨年自动修正）。
     - 商户/摘要：取同行左侧或紧邻上一行的非金额、非日期文本。
     - 卡片自动猜测：若截图文字中出现某张已录入卡片的「银行名」或「后四位尾号」，自动预选该卡片。
4. **识别预览与确认页**：
   - 以可勾选列表展示所有解析出的待入账条目（支持切换归属卡片、修改金额/日期/商户/分类、删除误识别项、或手动新增一条）。
   - **重复提示**：若同卡片、同日期、同金额已存在记录，高亮「可能重复」标签并默认取消勾选，防止重复截长图时重复记账。
   - 点击「确认入账」批量写入 `SwiftData`，并同时保留纯「手动记一笔」和「按月补录汇总」入口。

### 5.5 月度统计与信用卡管理
- **统计周期切换**：支持按 **自然月**（如 `2026年12月`）查看所有卡的月度汇总；点进某张信用卡详情时，额外支持切换 **账单周期** 查看本期已出/未出账单。
- **可视化图表（Apple `Charts`）**：
  - 当月各卡消费横向柱状图（按金额降序，一目了然哪张卡刷得最多）。
  - 近 6 个月总消费趋势柱状图/折线图。
  - 按银行汇总视图（同一家银行多张卡合并统计）。
- **免息期与年费**：
  - 根据「今天日期 + 各信用卡账单日 + 还款日」自动计算今天刷每张卡可享受的**免息天数**并排序。
  - 统计年费周期内该卡有效消费笔数（不含退款），展示 `已刷 X / Y 笔` 进度条。
- **汇总与明细共存规则（默认设计决策）**：若同一张卡在同一个月内既有单笔记录又有 `.monthlySummary` 月度汇总记录，统计时直接**累加**（不覆盖），方便用户既能全月记汇总、也能记部分明细再补差额；年费刷卡进度按非退款记录的 `swipeCount` 累加计算。
- **已归档/销户卡片（`isArchived`）行为（默认设计决策）**：归档后的卡片从「卡册」主列表隐藏（可在筛选器选「已归档」查看或恢复），自动排除在「还款与免息」「本地还款提醒」「OCR 卡片自动匹配」之外，但**历史月份的统计报表仍保留其历史消费记录**，防止销卡导致历史账单对不上。
- **本地还款提醒**：对未归档且设置了还款日的信用卡，在设置页开关开启后，通过 `UNUserNotificationCenter` 按月重复调度本地提醒（如还款日前 3 天上午 09:00）。

### 5.6 备份与恢复（防 SideStore 重装丢数据）
- 导出单一 `.cardvault`（实质为 JSON 或 AES-GCM 加密的 JSON，内含 Base64 编码的自定义卡面图）文件到「文件」App。
- 导出时提供开关：**「包含敏感信息（完整卡号/CVV/密码）」**——若勾选则强制用户输入备份口令，使用 `CryptoKit.AES.GCM` + PBKDF2/SHA256 派生密钥加密后再导出；不勾选则只导出卡片基础信息、卡面与消费记录。
- **导入恢复语义（默认设计决策）**：导入 `.cardvault` 时提供两种模式，**默认采用「智能合并（按 UUID 去重更新）」**（新增不存在的卡片和消费记录，更新同 UUID 卡片元数据，且若备份文件不含敏感字段，则**保留**本机 Keychain 中已有的敏感信息不清空）；同时提供「清空本地并完全恢复」选项（需二次确认弹窗）。

---

## 6. 留给实现阶段决定的细节（Left to Builder）

- 具体的 SwiftUI 动画、深色/浅色模式配色细节与各银行预设渐变色 Hex 值。
- `ScreenshotBillParser` 的具体正则表达式组合与单元测试用例集（覆盖微信、支付宝、云闪付、招行、工行、建行等典型 OCR 文本输出）。
- XcodeGen `project.yml` 的具体 Bundle Identifier 占位符（如 `com.personal.cardvault`，SideStore 签名时会自动重写为用户的 Bundle ID）与 GitHub Actions `.github/workflows/build-ipa.yml` 细节。
- App 图标（Asset Catalog `AppIcon`）的矢量/程序生成方案。
