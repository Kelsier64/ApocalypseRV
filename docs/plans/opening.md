# 開局重做

[計畫總覽](README.md) · 設計見 [GDD 第 2 節](../../GDD.md#section-2)

分支 `codex/official-opening` 的第一階段已完成[開局地點與階段](../systems/opening.md)。每個種子從在線站的路盡頭開始，玩家在列印床醒來。第一次發動引擎才開始計時、推進天氣與戶外遭遇。第二座站一定廢棄、可測向、有路可達，列在主管清單首位。手冊已解鎖。

## 第二階段剩餘工作

同一個 PR 接著做以下內容，保留 [Demo](../../tests/playgrounds/dispatch_demo_world.gd) 的固定種子與劇本。

- **車是壞的。** Demo 的車完好、滿電。正式版的油箱全空、引擎耐久歸零，電池撐到簡報念完就報廢，不能再充電。不裝電池也能發動，不另外擋；主管的指令等有電後補念。
- **零件在地面層。** Demo 清空地面層，把材料放在地堡。正式版把電池放在派遣室、引擎維修包放在儲藏室、夠開到第二座站的汽油罐放在機房，不必下地堡。開局站固定有儲藏室和機房。
- **第一座站要收貨。** Demo 的第一座站已經交過貨。第一階段已排除修車物品。用 `RelayDispatch.opening_item()` 把指定的一件貨放在前任身上。
- **前任與啞彈。** 遺體、彈坑、貨，以及插在車外地上的啞彈。啞彈不能擋住車開走的路。
- **雷達範例。** Demo 只預先記一筆第二座站的方位。正式版寫入前任的軌跡和第一座站的兩筆方位。兩邊都用完整面板。
- **簡報。** Demo 已接上[車內歡迎錄音與主管簡報](../../world/relay/opening_briefing.gd)，識別音在錄音故障後響起。Demo 的車沒壞，所以那句改念 `Relay K7 repair required.`。正式版還要接上原句 `Vehicle repair required.`，並移除離開開局後才播的「前任失聯」那句。
- **第二座站的指令。** 收到 `StartRun.phase_changed("started")` 時，用 `WorldField.opening.second_id` 找到站號，訊息列顯示 `Station <code> requires power. Locate the station.`，主管念 `Survey station <code>. Battery required.`
- **手冊。** 把野外終端放在車內看得到的地方。
- **道具箱。** 放入 GDD 列的前任日用品，開局站的需求排除箱子裡有的東西。
- **送貨口與電池座。** 發動前退回修車零件；所有中繼站只收有電的電池。

雷達的 Sector 與 Gain 維持手動，面板不改。

## 試玩時要看

- 沒玩過的人聽完錄音和主管的指令，知不知道要去找零件，進站後能不能從前任身上的貨學會交貨。
- 簡報長度會不會讓人想走開；每局重聽會不會煩；走出車外後還聽不聽得清楚。現在就能在 [Demo](../../tests/playgrounds/dispatch_demo_playground.tscn) 的 `Wake on the print bed` 聽。
- 看不看得懂前任的測向範例，到第二座站時會不會自己用雷達。
- 會不會發現前任身上的貨就是這座站要的。
