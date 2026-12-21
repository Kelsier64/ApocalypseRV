# 終端風格 HUD

設計意圖見 [GDD 操作原則](../../GDD.md#section-3)的「畫面介面是派遣員的連線讀數」，版面與互動見 [HUD 草稿](../reference/mockups/terminal-hud.html)（用瀏覽器開啟，右側按鈕可推送事件、切換場景與訊號）。目前全部未實作。

## 現況

- 生命數值、道具欄與操作提示用 [IndustrialTheme](../../core/industrial_theme.gd)：[health_bar_ui.gd](../../player/health_bar_ui.gd)、[inventory_ui.gd](../../player/inventory_ui.gd)、[control_hints.gd](../../player/control_hints.gd)。
- 平板、訓練終端與測繪平板用 [RVTerminalTheme](../../equipment/terminal_theme.gd) 與[元件工廠](../../equipment/terminal_components.gd)。
- 互動提示在 [player_interact.gd](../../player/player_interact.gd)，廣播字幕在 [broadcast_captions.gd](../../core/audio/broadcast_captions.gd)。
- 手電筒、手槍與進食進度各有一個寫死的提示標籤，掛在 `inventory_ui.gd` 選中的格子上方。
- 縮放與 F12 顯示開關沿用 [UILayout](../../core/ui_layout.gd) 與 [HUDVisibility](../../core/hud_visibility.gd)。

## 階段

順序：1 → 2 → 3，之後 4、5、6 依各自的前置條件接上。每階段交幾張代表性截圖給使用者確認。

### 第 1 階段：統一終端主題

- 螢幕介面共用一套終端主題：沿用 `RVTerminalTheme` 的字型，加上網路用的青瓷綠與儀表板三色；`IndustrialTheme` 的使用處改過來，用不到就刪掉。
- 生命數值改成字元進度條；互動提示、操作提示與字幕換成同一套樣式，位置不變。

完成條件：遊戲內所有 HUD 只剩一套主題，F12 與縮放照常。

### 第 2 階段：道具欄

- 無框圖示列：圖示沿用 `InventoryItemIcons`，選中的亮起並加底線，其他變暗；大型物品標 2H，其他欄位變暗。
- 有電量的物品在圖示下方顯示細電量線。
- 手持物讀數：物品依自己的狀態提供一行讀數，取代三個寫死的提示標籤，新物品不必改 HUD。

完成條件：電池、手電筒、手槍、彈盒、食物與大型物品的讀數都由物品提供；在夜間場景確認未選中的圖示仍看得清楚。

### 第 3 階段：訊息列

- 一個 HUD 訊息列節點，所有系統用同一種訊息（來源、嚴重度、文字、顯示時間）推進來；打字機效果、淡出、最多四行、相同訊息合併計數。
- 先接 SYS 檢查點存檔與 LNK 重新列印。

完成條件：訊息列的規則有自動測試，不必啟動整個遊戲。

### 第 4 階段：連線狀態

- 左上角單位代號與連線狀態；離開訊號範圍時網路訊息斷續、顯示 NO CARRIER，恢復後補發。
- 前置：中繼站涵蓋範圍，見[中繼站派遣](relay-dispatch.md)第 4 階段；GDD 第 9 節的涵蓋半徑仍待決定。

### 第 5 階段：派遣通知

- 中繼站派遣第 3 階段落地時，把清單更新、配額將到期、授權打擊與交貨確認接到訊息列。

### 第 6 階段：多人

- 合作模式動工時，接上單位連線與離線訊息。

## 待試玩確認

- 未選中的道具圖示先用六成亮度，夜裡與暗處是否看得清。
- 訊息列的淡出時間與打字速度。
