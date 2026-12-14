# CardVault（卡册）

一款 **100% 离线、零第三方依赖、高颜值** 的个人 iOS 银行卡/信用卡收藏与月度消费统计 App，专为通过 **SideStore** 免费 Apple ID 侧载自用设计。

## 核心特性
- **多银行实体卡册**：支持储蓄卡与信用卡分类、双列卡墙/大图列表切换、20+ 国内主流银行渐变卡面及相册自定义卡面（`1.586:1` 实体卡比例）。
- **离线截图 OCR 记账**：基于 iOS 原生 Apple Vision（中英文离线 OCR），支持从微信、支付宝、云闪付及银行 App 账单截图中自动拆出日期、金额、商户，带重复记录提示与预览确认页，同时兼容手动单笔与月度汇总补录。
- **月度按卡统计**：自然月/账单周期统计每张卡消费总额、按银行汇总、近 6 个月消费趋势图（Apple `Charts`）。
- **还款与免息期**：自动计算今日刷哪张信用卡免息期最长、还款倒计时、免年费刷卡笔数进度及本地定时提醒。
- **隐私与备份**：完整卡号/CVV/密码备注独立加密存放在 iOS Keychain；支持全屏面容 ID 锁；支持导出/导入 `.cardvault`（可选 AES-256-GCM 加密）备份文件防侧载重装丢数据。

## 如何自动构建 `.ipa` 并用 SideStore 验证安装

1. 在 GitHub 上新建一个**私有（或公开）仓库**，将本项目推送上去：
   ```bash
   git remote add origin https://github.com/<你的用户名>/<仓库名>.git
   git push -u origin main
   ```
2. 进入 GitHub 仓库的 **Actions** 标签页，等待 `Build Unsigned iOS IPA` 工作流自动完成（约 2–3 分钟，使用免费的 `macos-latest` 云端 Mac 自动执行：XcodeGen 生成工程 → 跑完 iOS 模拟器单元测试 → 构建未签名 `CardVault.ipa`）。
3. 构建变绿后，点进该次运行，在底部的 **Artifacts** 中下载 **`CardVault-unsigned-ipa`**，解压得到 `CardVault.ipa`。
4. 将 `CardVault.ipa` 传到 iPhone，在 **SideStore** 中点击左上角 `+` 选择该 `.ipa` 签名安装即可。
