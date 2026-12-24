# 終端風格 HUD

設計意圖見 [GDD 操作原則](../../GDD.md#section-3)的「畫面介面是派遣員的連線讀數」，版面與互動見 [HUD 草稿](../reference/mockups/terminal-hud.html)（用瀏覽器開啟，右側按鈕可推送事件、切換場景與訊號）。草稿包含尚未接入的網路與派遣事件。

## 已實作，待試玩

1. [生命讀數](../../player/health_bar_ui.gd)採四行細刻度與 30% 均勻黑底。讀數、[操作提示](../../player/control_hints.gd)與[字幕](../../core/audio/broadcast_captions.gd)共用 [RVTerminalTheme](../../equipment/terminal_theme.gd)。目前顯示原型代號 K-47，訊號欄留待第 4 階段。
2. [道具欄](../../player/inventory_ui.gd)使用無框縮圖、底線與電量線。[手持物讀數](../../core/item_readout.gd)只顯示名稱和狀態。按鍵集中在右側 J 提示區，雙手搬運時不重複列出限制。
3. [訊息列](../../player/hud_feed.gd)接上成功的 F6 存檔與列印後甦醒。相同來源、嚴重度和內容合併次數，最多四行。規則測試見 [test_item_player](../../tests/test_item_player.gd)。

## 後續階段

### 第 4 階段：連線狀態

- 左上角單位代號與連線狀態；離開中繼站涵蓋範圍時顯示 NO CARRIER，主管的文字訊息照常完整送達，不延後也不補發；只有聲音會斷續。
- 資料來源：[中繼站涵蓋範圍](../systems/dispatch.md#relay-coverage)的 `coverage_gap`，負值代表在範圍內。

### 第 5 階段：派遣通知

- 中繼站派遣第 3 階段落地時，把清單更新、配額將到期、授權打擊與交貨確認接到訊息列。

### 第 6 階段：多人

- 合作模式動工時，接上單位連線與離線訊息。

## 待試玩確認

- 未選中的道具圖示使用 76% 不透明度，夜裡與暗處是否看得清。
- 訊息列的淡出時間與打字速度。
