# 終端風格 HUD

設計意圖見 [GDD 操作原則](../../GDD.md#section-3)的「畫面介面是派遣員的連線讀數」，版面與互動見 [HUD 草稿](../reference/mockups/terminal-hud.html)（用瀏覽器開啟，右側按鈕可推送事件、切換場景與訊號）。草稿包含尚未接入的網路與派遣事件。

## 已驗收

1. [生命讀數](../../player/health_bar_ui.gd)、[操作提示](../../player/control_hints.gd)與[字幕](../../core/audio/broadcast_captions.gd)共用 [RVTerminalTheme](../../equipment/terminal_theme.gd)。生命讀數上方顯示單位編號與連線狀態。
2. [道具欄](../../player/inventory_ui.gd)使用無框縮圖、底線與電量線。[手持物讀數](../../core/item_readout.gd)只顯示名稱和狀態。按鍵集中在右側 J 提示區，雙手搬運時不重複列出限制。
3. [訊息列](../../player/hud_feed.gd)接上成功的 F6 存檔與列印後甦醒。相同來源、嚴重度和內容合併次數，最多四行。`pin()` 另在最下面固定一行，不佔這四行，幾秒後變暗，`unpin()` 後才淡出；目前只有 Demo 的提示使用。規則測試見 [test_item_player](../../tests/test_item_player.gd)。

## 待試玩

生命讀數、天數與時間、操作提示已改成點陣終端字，不照草稿的樣式，外觀以程式為準。訊息列、字幕、道具欄與互動提示仍是平滑字型，看過這三塊再決定要不要一起換。

第 4 階段的連線狀態已完成，規則見[中繼站涵蓋範圍](../systems/dispatch.md#relay-coverage)，要看的項目在[計畫總覽](README.md#待人工驗收)。

## 後續階段

### 第 5 階段：派遣通知

- 清單更新、配額將到期、授權打擊與交貨確認已隨[派遣系統](../systems/dispatch.md)接到訊息列。剩下對照草稿確認措辭與時機，再結束這個階段。

### 第 6 階段：多人

- 合作模式動工時，接上單位連線與離線訊息。
