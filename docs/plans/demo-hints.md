# Demo 提示改版

設計已定案，尚未實作。範圍是[十分鐘 Demo](../../tests/playgrounds/dispatch_demo_world.gd)的主管指令與按鍵提示，以及兩個車內終端的名稱。設計意圖見 [GDD 操作原則](../../GDD.md#section-3)的「訊息列」。

## 要解決的問題

- 指令約 9 秒後淡出，漏看就不知道要做什麼；在地堡裡重複計時停住，找東西最久的地方沒有提醒。
- 右側 J 提示區在空手與駕駛座上是空白，沒有教移動、手電筒與開車。
- 車內兩台終端一台叫 `Tablet Screen`，一台叫 `Survey Tablet`，位置相近，瞄準時也不顯示名稱。
- 雷達要調頻率、轉方位再記錄，而且指令給的頻率鎖不到訊號，見[已知問題](../../ISSUES.md#demo-survey-order-gives-a-frequency-that-cannot-lock)。

## 分工

- **訊息列（DSP）** 說做什麼、在哪裡，不寫按鍵。
- **右側 J 提示區** 說怎麼按。不另外做介面，按 J 整塊隱藏。
- **雷達畫面** 會蓋住前兩者，所以它的步驟寫在自己畫面裡。

## 主管指令

最新一條不淡出，幾秒後變暗，那一步完成才換下一條。不另設常駐任務列。被 Raker 或巨人追時隱藏，脫身後恢復。沒有進展時，語音照舊重複一次。怪物、死法、打擊中怎麼活下來與配額逾期都不提示。最後一次重印醒來後沒有指令。

| 時機 | 文字 |
|---|---|
| 醒來 | Station K7 needs a battery. Materials are at station K0. Follow the red lights. |
| K0 門口 | Recover a car battery and a field telephone from the level below this station. |
| K0 一樓 | Find the steel door. The service stairs lead to the lower level. |
| 樓梯間與地堡 | Recover a car battery and a field telephone. |
| 只拿到一件 | Car battery recovered. Field telephone still required.（反過來也有一句） |
| 兩件都拿到 | Salvage complete. Return to vehicle. |
| 走近 RV | Drop the salvage into the vehicle recycler. |
| 材料足夠 | Materials complete. Order a battery at the vehicle terminal, right wall. |
| 電池完成 | Battery complete. Take it from the print bed. |
| 拿到電池 | Locate station K7. Take the driver's seat and open the radar. |
| 定位完成 | Station K7 located, 1.4 km south. Follow the road. |
| 路的盡頭 | Road ends. Station K7 is ahead. Bring the battery. |
| 進入 K7 | Install the battery. Socket is in the dispatch room. |
| K7 復電 | Station K7 requires duct tape. Use the delivery hatch in the dispatch room. |
| 交完，或沒交就離站 | Return to vehicle. |

站的代號、方位與距離由程式帶入，不寫死。語音沿用現有詞庫，內容可以比文字短；定位那句不再念頻率。

## 按鍵提示

沿用 [control_hints.gd](../../player/control_hints.gd) 的排法：下一步該按的鍵在最上面，用琥珀色，其他可用的鍵在下面。學會的步驟不再出現。

| 時機 | 顯示 | 範圍 |
|---|---|---|
| 剛醒來，走幾步後消失 | `W A S D` Move、`Shift` Sprint | Demo |
| 進入地堡且手電筒沒亮 | `1` Take flashlight，拿出後 `RMB` Turn on | Demo |
| 拿著小物品對著回收機 | `G` Drop into recycler | 共用 |
| 瞄準右牆終端 | `Hold E` Open vehicle terminal | 共用 |
| 瞄準雷達 | `E` Open radar | 共用 |
| 手持手電筒 | `RMB` Turn on / Turn off | 共用 |
| 駕駛座，還沒定位 K7 | `RMB` Open radar | Demo |
| 駕駛座，一次只顯示下一步 | `B` Start engine → `Space` Release parking brake → `C` First gear → `W` Accelerate、`A D` Steer；車開動後收起 | 共用 |
| 第一次轉速偏高 | `R` Shift up | 共用 |
| 到達路的盡頭 | `S` Brake，停下後 `E` Leave seat | Demo |

主遊戲的 J 提示區維持預設隱藏。撿東西、裝電池與交貨口的提示已經有了，不動。小物品是否丟進回收機就會處理，實作時要先在遊戲裡確認。

## 兩個終端

- 右牆的車輛終端統一叫 `Vehicle Terminal`，儀表板與手持的測繪平板統一叫 `Radar`。顯示名稱、瞄準提示、畫面標題與指令都改，主遊戲也一樣。只改顯示文字，不改 `item_name` 等識別用的值。
- Demo 等玩家製作電池時，車輛終端直接開到 Crafting 頁並選好電池，按 `Enter` 就開始。

## 雷達

Demo 只留轉方位。上一具身體測過 K7 一次，所以頻率留在 K7 的確切值，方位停在它當時測的西邊，K7 不在開場的扇區內。

1. `Turn the radar south until the signal locks.`
2. `Signal locked. Press Enter to log.`
3. `Station K7 located. Press Esc to close.`

Demo 裡用不到的扇區、增益、頻譜調整、地形掃描、配對與待機變暗。主遊戲的雷達操作不變。

## 完成條件

- Demo 四個情境的 `--capture` 通過，並檢查：指令留到步驟完成、被追時隱藏、照指令轉方位就能鎖定並定位。
- 更新 [environment.md](../systems/environment.md)、[items.md](../systems/items.md)、[demo-release.md](../guides/demo-release.md) 連到的玩家說明，以及[計畫總覽](README.md#待人工驗收)裡「Demo 的主管指令」與「Demo 的測向定位」兩列。
- 刪除已修好的已知問題與本計畫。
