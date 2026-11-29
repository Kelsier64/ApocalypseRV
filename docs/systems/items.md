# 物品與背包

所有能搬的東西都是同一種物品：廢料、油桶、電池、輪胎、引擎，連拆解機與工作台這些設備也是。這份文件說明物品的共用規則、背包、固定放置與支撐、車上倉庫，以及手電筒、指南針、手槍等手持物。設備各自的功能見 [rv](rv.md) 與 [economy](economy.md)，食物與玩家狀態見 [player](player.md)。

## 功能一覽

| 功能 | 範圍 | 來源 | 測試場 |
|---|---|---|---|
| 物品 | 拾取、丟棄、耐久、固定與掉落的共用行為 | [Item](../../props/item.gd)、[ItemDefinition](../../core/item_definition.gd)、[ItemState](../../core/item_state.gd) | [item](../../tests/playgrounds/item_playground.tscn) |
| 背包 | 六格，每件一格，不堆疊 | [PlayerInventory](../../player/player_inventory.gd)、[inventory_ui.gd](../../player/inventory_ui.gd) | |
| 固定放置 | 預覽、旋轉、微調、確認與拆卸 | [equipment_placement.gd](../../player/equipment_placement.gd)、[PlacementRules](../../core/placement_rules.gd) | |
| 支撐與掉落 | 物品記得自己固定在誰身上；支撐沒了就掉下來 | [ItemMount](../../core/item_mount.gd) | |
| 車上倉庫 | 每輛車一份道具倉庫，經由道具箱存取 | [item_box.gd](../../equipment/item_box.gd)、`Chassis.stored_items` | |
| 回收物 | 具名的廢料外觀，由生成位置決定是哪一款 | [ScavengeLoot](../../core/scavenge_loot.gd)、`props/scavenge_loot/` | |
| 手電筒 | 手持照明，電量有限 | [Flashlight](../../props/flashlight.gd) | [bunker](../../tests/playgrounds/bunker_playground.tscn) |
| 電子指南針 | 指向最近的巨型避難所 | [electronic_compass.gd](../../props/electronic_compass.gd)、[BuildingLocator](../../core/building_locator.gd) | |
| 野外終端 | 手持顯示玩家狀態與時間 | [field_terminal.gd](../../props/field_terminal.gd) | |
| 短波收音機 | 間歇收到廣播與干擾訊號，聲音從實體道具傳出 | [shortwave_radio.gd](../../props/shortwave_radio.gd) | [player_carry](../../tests/playgrounds/player_carry_playground.tscn) |
| 手槍與彈藥 | 單發射擊、瞄準、換彈 | [player_weapon.gd](../../player/player_weapon.gd)、[PistolRules](../../core/pistol_rules.gd) | [pistol](../../tests/playgrounds/pistol_playground.tscn) |

自動測試：[test_item_player.gd](../../tests/test_item_player.gd) 涵蓋拾取、放置、支撐與手持物；[test_item_persistence.gd](../../tests/test_item_persistence.gd) 涵蓋物品狀態的保存；[test_pistol.gd](../../tests/test_pistol.gd) 涵蓋手槍。

## 規則與數值

### 背包

- 背包有 `PlayerInventory.MAX_SLOTS` 格。每件物品佔一格，不堆疊。
- 物品分小型與大型。大型物品要用雙手，背包裡最多一件；撿起後自動選取，而且鎖住欄位切換，直到丟掉、用掉或存進倉庫。
- 手上拿著大型物品時不能攀爬，也不能駕駛。攀爬途中拿到大型物品會安全脫離，回到一般移動。
- 哪些物品是大型由各自的 `ItemDefinition.is_large` 決定。油桶、引擎、屍體與大多數設備是大型；輪胎、電池與教學終端是小型。
- 駕駛時畫面不顯示背包欄。

### 拾取與丟棄

- 散落的物品按 E 撿起，按 G 丟出手上選取的物品。
- 撿不起來的情況：背包滿了、已經有一件大型物品、手臂不能用、物品正在被設備處理，或玩家不在一般操作狀態。
- 固定住的物品要長按 F 兩秒才能拆下來收進背包。

### 固定放置

- 手持物品時短按 F 進入放置預覽。預覽期間物品仍在背包裡，手上的模型暫時隱藏，只顯示目標位置的輪廓。
- 預覽中：Q／E 旋轉，方向鍵微調位置，R 切換貼面或直立，左鍵確認，右鍵或 Esc 取消。按 G 會先取消預覽再把物品丟出去。
- 確認成功後物品才離開背包。取消時物品留在背包，恢復手持顯示。
- 可以固定在地形、靜態建築、車殼的固定部位，以及其他已經固定好的物品上。
- 不能固定在散落的物品、角色、會動的門扇與坡板上，也不能和其他東西重疊。有些設備要求保持直立，或要求前方留出操作空間（`ItemDefinition.requires_upright`、`placement_clearance`）。
- 設備要固定在 RV 上、沒有損壞而且啟用中才會運作。

### 支撐與掉落

- 固定的物品記得自己的支撐是誰：車殼的某一片、地面，或下面另一件物品。
- 支撐被拆掉或毀掉時，上面的物品停止運作並掉下來，帶著支撐點當時的速度。疊在它上面的物品也跟著各自掉落。
- 掉下來的物品保留原本的身分、耐久、電量與內容，可以再撿起來或重新固定。掉落本身不造成損傷。
- 設備被拆下或掉落時只收尾一次：工作台退回還沒做完的材料，拆解機吐出還沒處理完的東西。

### 耐久與損壞

- 每件物品有自己的耐久。耐久歸零時設備停止運作，大多數物品會直接消失。
- 物品不受一般怪物攻擊影響。例外是 Slender Speaker 的砸擊，見 [enemies](enemies.md)。

### 車上倉庫

- 每輛車有一份道具倉庫，容量是 `Chassis.item_capacity`。每件物品佔一格，存進去再拿出來仍是同一件，耐久與電量不變。
- 倉庫屬於車，不屬於道具箱。同一輛車上的道具箱開的是同一份倉庫；拆掉或弄壞道具箱不會帶走裡面的東西，只是暫時拿不到。
- 開箱不耗電。倉庫滿了、背包滿了，或背包已有大型物品時，轉移會被拒絕，物品留在原處。
- 材料（金屬、電子廢料等）是車上的數值庫存，不佔倉庫格，見 [economy](economy.md)。

### 回收物

野外的廢料有幾種具名的外觀（`ScavengeLoot.SCENES`）。同一個生成位置永遠是同一款，由位置的識別字串決定，不消耗生成用的亂數。教學倉庫另有六款固定的回收物，見 [opening](opening.md#warehouse-spare-supplies)。

### 手電筒

- 選取在手上時按右鍵開關。光束從燈頭沿視線方向照出，抬頭和低頭時都跟著轉，並會被牆擋住。外圍散光也會照亮霧氣。
- 只有實際拿在手上亮著時才耗電，滿電可以亮 `Flashlight.DRAIN_SECONDS` 秒。電用完就熄滅，目前不能充電，也不能換電池。
- 切換物品、收起、丟掉或存進倉庫都會關燈。操作介面、轉場、入座與死亡期間不照明也不耗電。
- 被怪物抓住時，原本亮著的手電筒會繼續亮著並照向怪物；原本關著的不會自己打開。
- 手上拿著大型物品時不能用手電筒。
- 取得方式：工作台製作，或單間車庫的起始物資。教學基地不提供。

### 電子指南針

- 選取在手上時自動搜尋，顯示最近一座巨型避難所的方向與水平距離，包含還沒載入的。搜尋範圍是 `BuildingLocator.SIGNAL_RANGE`。
- 搜尋中顯示 `SCANNING`。範圍內沒有目標，或玩家在室內副本裡，顯示 `NO SIGNAL`。
- 不耗電。取得方式：教學倉庫有一個，或工作台製作。

### 野外終端

選取在手上時，螢幕顯示生命、體力、飢餓、SAN，以及遊戲內的日期與時間。在室內副本裡沿用外面世界的時鐘。取得方式：教學倉庫有一個，或工作台製作。

### 短波收音機

- 用工作台製作 `Shortwave Radio`。手持時按右鍵開關，固定放置後對它按 E 開關。琥珀色燈亮起代表開機。
- 開機後先等一小段時間，再收到主管用詞庫拼出的廣播或載波音；廣播內容、模板與字幕規則見[車內調度喇叭](rv.md#onboard-dispatch-speaker)。持續收聽時，每段結束後等隨機時長，相鄰兩段會使用不同的音檔。短波收音機與調度喇叭共用[曲目與排程](../../core/audio/broadcast_schedule.tscn)，各自抽取 `BroadcastSchedule.FIRST_SIGNAL_DELAY` 和 `SIGNAL_GAP` 範圍內的延遲。手持收音機的收訊不受路線壓力影響。
- 聲音隨距離衰減。丟在地上或固定放置時仍能播放。收進背包欄後安靜，再拿在手上時依原本的開關位置恢復。收音機使用內部電源。

### 手槍

- 左鍵單發，按住右鍵瞄準，R 換彈。放置預覽中的 R 仍然是切換放置模式。
- 彈匣容量、每盒彈數、傷害、射擊間隔、射程與換彈時間都在 `PistolRules`。沒有穿透，也沒有爆頭加成。
- 彈藥盒每盒佔一格。換彈完成時依背包順序從彈藥盒補滿，空盒自動移除。
- 射擊需要至少一隻可用的手臂，換彈需要兩隻。
- 不能開槍的情況：衝刺、攀爬、趴著移動、入座、操作介面、放置預覽、被抓住。這些情況也會中斷換彈，不扣彈。趴著不動時可以開槍。
- 槍聲不會引來敵人。在戶外開槍有回音，越遠聽越明顯；在車廂內或室內開槍沒有。
- 取得方式：工作台製作，或單間車庫的起始物資。教學基地不提供，野外也不會生成。
- 各種怪物中彈的反應見 [enemies](enemies.md)。

### 快捷欄

畫面底部六格顯示背包。每格是物品模型的預先拍好的圖示，選取的格子有金色框線，物品名稱顯示在該格上方。大型物品標示 `2H`；手電筒顯示電量與開關；手槍與彈藥盒顯示剩餘彈數。

## 實作契約

### 物品的身分與狀態

- 每件物品有一個 `persistent_id`。物品進背包、進倉庫、存檔再讀回，都是同一個 ID。
- `capture_item_state` 與 `restore_item_state` 是物品狀態進出背包、倉庫與存檔的唯一格式。子類別把自己的狀態放在獨立的欄位裡（例如 `flashlight`、`battery`、`training_terminal`），不共用別人的欄位。合法的欄位由 `ItemState` 檢查。
- 背包裡的物品只是一筆紀錄（名稱、大小、場景路徑、狀態），不是節點。手上顯示的模型與放置預覽是 `presentation_only` 的副本：沒有碰撞，不加入物品群組，不啟動任何服務。
- 手電筒的電量以背包紀錄為準，手上的模型只負責顯示；耗電在 `player/player.gd` 計算。

### 固定與支撐

- 「掛在哪個節點底下」和「支撐是誰」是兩件事。固定在 RV 上的物品掛在車底下並向車登記；固定在地面或建築上的物品掛在世界的物件容器底下。這樣區塊卸載時不會把貨物一起刪掉。
- `ItemMount.attach` 是固定的唯一入口，`ItemMount.release` 是解除的唯一入口。
- 支撐發出 `removing` 或離開場景樹時，物品先停止服務並記下當時的速度，下一個時機才真正解除固定。
- `_stop_service_once` 保證收尾只做一次。子類別把退料、吐出物品等動作寫在 `_on_service_stopped`。
- 物品在世界之間搬移（讀檔、進出副本、場址收起）時要先呼叫 `begin_world_transfer`，否則離開場景樹會被當成支撐消失而觸發收尾。

### 放置規則

- 預覽與確認用同一個函數 `PlacementRules.rejection_reason`，所以預覽顯示可以放，確認時就不會被另一套規則拒絕。
- 檢查順序：支撐是否合格 → 接觸點是否在可掛載的區域 → 直立要求 → 與所有碰撞層的重疊 → 操作空間。
- 支撐鏈往下追到底：鏈上任何一件物品正在被撿起、掉落、毀壞或預覽中，整條鏈都不能當支撐；鏈回到自己身上也會被拒絕。
- 車梯有額外的要求：背面要真的貼著牆，而且與牆面平行。
- 確認時會再檢查一次位置、距離、手臂與背包裡的那一格，都通過才建立實物並從背包移除。

### 指南針的搜尋

- 搜尋在背景執行緒進行，用自己的一份 `WorldField`，完成後才回到主執行緒更新讀數。
- 手持期間每 `SCAN_INTERVAL` 秒或移動一段距離後重新搜尋。箭頭與距離每一幀更新。
- 只查玩家所在世界的生成器；換了世界，舊的搜尋結果會被丟掉。
- 散落在地上與預覽中的指南針不搜尋。

### 新增物品

- 在 `props/` 或 `equipment/` 建立根節點繼承 [Item](../../props/item.gd) 的場景。新物品用 [ItemDefinition](../../core/item_definition.gd) 填寫名稱、大小、重量、耐久、RV 連線與拆解產出。舊場景可沿用節點的匯出欄位。名稱須為英文且不重複。
- 把場景加到 [SaveSceneCatalog](../../core/save_scene_catalog.gd) 的 `PROPS` 或 `DEVICES`。`rv/battery_socket.tscn` 有自己的登錄。存檔和教學階段重來共用這份[白名單](saves.md#scene-whitelist)。車殼面板屬於 `RVStructurePanel`，由車體槽位保存。
- 製作透明背景的背包 PNG，並用場景路徑加到 [InventoryItemIcons](../../core/inventory_item_icons.gd) 的 `ICONS`。
- 若程式用名稱判斷物品身分，在 [ItemNames](../../core/item_names.gd) 定義常數。常數值要和場景實際使用的名稱相同。
- 若可製造，在 `equipment/` 建立 `*_recipe.tres` 並加到 [RecipeCatalog.all()](../../equipment/recipe_catalog.gd)。配方 ID 不可重複。輸出場景與名稱要相符，成本使用遊戲已有的材料名稱。
- 若可食用，場景使用 [FoodDefinition](../../core/food_definition.gd)，並把場景與同一份定義加到 [FoodCatalog](../../core/food_catalog.gd)。
- 若可替換一般搜刮點的廢料，把小型物品場景加到 [ScavengeLoot.SCENES](../../core/scavenge_loot.gd)。補給名稱直接取自場景。

[test_item_catalog](../../tests/test_item_catalog.gd) 自動核對登錄與場景。[item-index.ps1](../../scripts/agent/item-index.ps1) 從已匯入的資源產生目前的 Markdown 表格，輸出至終端。可用 `./scripts/agent/item-index.ps1 'battery'` 依名稱或路徑篩選。
