# 物資與材料擴充

第 1 階段已實作並驗收，使用既有物品場景。現行材料、配方及物資表見[經濟](../systems/economy.md)與 [POI](../systems/poi.md#site-loot-tables)。第 2 階段的設計已定案、尚未動工，內容寫到可以直接分成 Codex 任務；第 3 階段還要再討論細節。

## 第 2 階段

共 27 個新物品場景：17 件新廢料、3 件治療品、2 件照明、2 件野外修補品、3 件食物；另外 Raker remains 只改產出。數值是起始提案，實作時對照第 1 階段的產量與配方成本微調，並在 commit 訊息寫出最後採用的數字。

### 每件新物品都要

- 場景根節點繼承 `Item`，用 `ItemDefinition`（食物用 `FoodDefinition`）寫名稱、尺寸、重量、耐久與 `scrap_yields`。名稱用下表的英文，必須唯一。
- 登記到 `core/save_scene_catalog.gd`，背包圖示登記到 `core/inventory_item_icons.gd`。程式要比對名稱的物品，在 `core/item_names.gd` 加常數。
- 模型：低模、低解析、冷灰低飽和、磨損。網路配發的物品（Field Telephone、Military Radio Pack、Military Ration 包裝）用冷戰年代的類比設備風格。模型與貼圖上不放可讀文字或提示，標籤做成磨損、無法辨識的樣子（CLAUDE.md 規則 1）。
- 有清楚輪廓的物品走 agy 參考圖，再轉成 3D（`comfyui-image-to-3d`）。形狀簡單的（Bandage、Painkillers、Chemical Lightstick、Duct Tape、Extension Cord）可以直接手做低模。agy 只有 Claude 這邊能呼叫，Codex 不能生圖，所以參考圖要先準備好再交給 Codex。
- 完成後跑 `scripts/agent/item-index.ps1 -Write` 重新產生物品目錄。

### 新廢料

產量用第 1 階段的尺度：`+` 約 1–2、`++` 約 2–3、`+++` 約 4–5、`++++` 約 6–8。

| 物品 | 尺寸 | 重量（kg） | 回收產出 | 備註 |
|---|---|---:|---|---|
| Corroded Car Battery | 小 | 14 | Chemicals 2–3、Metal Parts 1–2 | 外觀像電池但不能裝車 |
| Alternator | 小 | 6 | Metal Parts 2–3、Electronic Scrap 1–2 | |
| Seat Cushion | 小 | 3 | Rubber & Plastic 2–3 | |
| Cracked Headlight | 小 | 1.5 | Electronic Scrap 1、Rubber & Plastic 1–2 | |
| Bald Tire | 小 | 9 | Rubber & Plastic 4–5 | 不能裝車 |
| Extension Cord | 小 | 1 | Electronic Scrap 1–2、Rubber & Plastic 1–2 | |
| Cleaning Supplies Jug | 小 | 2 | Chemicals 2–3 | |
| Propane Tank | 小 | 10 | Unrefined Fuel 3–5 | 引爆條件與油桶相同（被車高速撞到、從高處摔落、中槍），爆炸範圍與傷害約油桶的六成；固定在自己車上不會被自車引爆 |
| Plastic Water Drum | 大 | 8 | Rubber & Plastic 5–7 | |
| Field Telephone | 小 | 2 | Electronic Scrap 2–3 | |
| Empty Ammo Crate | 小 | 3 | Metal Parts 2–3 | 空箱，不含子彈 |
| Gas Mask | 小 | 1 | Rubber & Plastic 1–2、Chemicals 1 | 不能穿戴 |
| Military Radio Pack | 小 | 6 | Electronic Scrap 4–5 | |
| Circuit Board Rack | 大 | 25 | Electronic Scrap 6–8、Metal Parts 1–2 | 只出現在地堡深段與巨型避難所的 services 房 |
| Pharmacy Bottles | 小 | 1 | Chemicals 4–5 | |
| Cash Register | 小 | 8 | Electronic Scrap 2–3、Metal Parts 1 | |
| Vending Machine Core | 大 | 40 | Metal Parts 5–7、Electronic Scrap 1–2 | |
| Raker remains | 既有 | 既有 | Unknown Material 4–6、Unrefined Fuel 1–2 | 不用新模型，只改屍體產出；玩家屍體維持 10 |

### 治療

玩家目前不會自然回血，生命值只在換新身體時恢復。

- **只回生命值。** 斷肢只隨新身體復原，治療品不能接回。
- **使用方式跟進食相同。** 選在手上，長按右鍵到時間就生效；受傷等會打斷進食的狀況也會打斷，被打斷不消耗物品。
- **用完後持續回血。** 回血期間再受傷不會中斷已經開始的回血。同時用兩件時，各自的回血疊加。回血到滿就停止，多的不保留。
- 已滿血時不能使用，物品不消耗。
- 回血狀態跟受傷特效一樣是暫時效果，不存進檢查點（存檔凍結中）。

| 物品 | 重量（kg） | 使用時間 | 回血 | 取得方式 | 回收產出 |
|---|---:|---:|---|---|---|
| Bandage | 0.1 | 2 秒 | 5 秒內回最大生命的 25% | 合成站：Rubber & Plastic 2、Chemicals 1、耗電 0.5、2 秒；也能搜到 | Rubber & Plastic 0–1 |
| First Aid Kit | 1.2 | 4 秒 | 10 秒內回 70% | 只能搜到 | Chemicals 1–2、Rubber & Plastic 1 |
| Painkillers | 0.1 | 1 秒 | 60 秒內回 30% | 只能搜到 | Chemicals 1 |

Painkillers 的定位是危急時也來得及吃：一秒吃完，但回得慢。Bandage 與 First Aid Kit 則要先找安全的地方。

### 照明

GDD 規定黑影被光照到就發狂。兩件照明都算光源：照明範圍內的黑影一樣會發狂。

| 物品 | 重量（kg） | 規則 | 取得方式 | 回收產出 |
|---|---:|---|---|---|
| Road Flare | 0.3 | 拿在手上按右鍵點燃，點燃後不能熄滅。紅色強光，半徑約 10 m，燒約 90 秒後消失。可以拿著，也可以按 G 丟出去，落地後繼續燒。點燃前可存進背包或倉庫，點燃後收進背包會直接燒完消失 | 合成站：Chemicals 1、Unrefined Fuel 1、耗電 0.3、2 秒；也能搜到 | 點燃前：Chemicals 0–1 |
| Chemical Lightstick | 0.05 | 拿在手上按右鍵折亮，綠色微光，半徑約 3 m，亮約 10 分鐘（遊玩時間）後變成不發光、可回收的空棒。可以丟出或放置 | 只能搜到 | Rubber & Plastic 0–1 |

兩者都不耗電，跟手電筒互不影響。被 Raker 抓住時，手上點著的照明繼續亮，跟手電筒的規則一致。

### 野外修補（改變 GDD 規則）

使用者決定保留這兩件，並放寬「車體結構不能徒手修」的規則。實作時同步改 [GDD 第 3 節](../../GDD.md#section-3)與 [RV 系統](../systems/rv.md#damage-repair-and-tire-blowout)：車板的完整維修、重建與改型仍從平板施工；Duct Tape 是例外，可以徒手補一小段。

| 物品 | 重量（kg） | 規則 | 取得方式 | 回收產出 |
|---|---:|---|---|---|
| Duct Tape | 0.3 | 拿在手上，對著受損但還沒被打掉的車板按住 H 3 秒，用掉一捲，該車板回 40 HP，不超過上限。只要車停著，引擎可以不熄火；不耗材料也不耗電。被打掉的車板仍要從平板重建。滿血、移開或被打斷不消耗 | 合成站：Rubber & Plastic 2、Chemicals 1、耗電 0.3、2 秒；也能搜到 | Rubber & Plastic 1 |
| Tire Patch Kit | 1 | 拿在手上，對著輪胎（裝在車上或拆下來的都可以）按住 H 4 秒，用掉一包，輪胎回滿，爆胎也一併修好。車要停著，引擎可以不熄火，不耗材料。沒拿 Patch Kit 時，H 照舊是花 Metal Parts 的維修 | 合成站：Rubber & Plastic 3、Chemicals 1、Metal Parts 1、耗電 0.5、3 秒；也能搜到 | Rubber & Plastic 1–2 |

手上選的物品決定 H 做什麼：拿 Duct Tape 對車板、拿 Patch Kit 對輪胎時用物品修，其他情況維持現有的 H 規則。

### 食物

沿用 `FoodDefinition` 與 `FoodCatalog`。

| 物品 | 重量（kg） | 飽食 | SAN | 進食時間 | 其他 |
|---|---:|---:|---:|---:|---|
| Military Ration | 0.6 | 70 | 0 | 4 秒 | 網路配給品 |
| Canned Peaches | 0.4 | 25 | 20 | 2 秒 | |
| Instant Coffee | 0.1 | 5 | 0 | 1 秒 | 之後 120 秒內耐力恢復速度 ×1.5。要在 `FoodDefinition` 加限時效果欄位；效果不存檔，不能疊加，再喝只重設時間 |

### 物資表

在第 1 階段的表（`world/loot_tables/*.tres`）加入新物品，既有內容保留。大型物品只放在能容納的擺放點；沒有合適的點就跳過，不硬塞。

| 表 | 常見 | 少見 | 稀有 |
|---|---|---|---|
| `wreck` | Corroded Car Battery、Seat Cushion、Cracked Headlight、Bald Tire | Alternator、Tire Patch Kit、Road Flare | |
| `camp` | Extension Cord、Cleaning Supplies Jug | Propane Tank、Bandage、Canned Peaches、Chemical Lightstick | Painkillers |
| `checkpoint` | Empty Ammo Crate、Field Telephone | Gas Mask、Road Flare、Military Ration | Military Radio Pack、First Aid Kit |
| `shed` | Extension Cord、Cleaning Supplies Jug、Bald Tire | Duct Tape、Tire Patch Kit、Plastic Water Drum | |
| `cargo` | Empty Ammo Crate | Plastic Water Drum、Propane Tank | |
| `rest` | Instant Coffee、Canned Peaches | Cleaning Supplies Jug | Painkillers |
| `civilian_shelter` | Pharmacy Bottles、Extension Cord | Bandage、Canned Peaches | First Aid Kit |
| `megashelter` | Military Ration、Bandage | Field Telephone、Pharmacy Bottles | First Aid Kit；services 房另有 Circuit Board Rack |
| `orbit_dispatch` | Cash Register、Field Telephone | | |
| `orbit_kitchen` | Canned Peaches | Instant Coffee | |
| `orbit_freight_*` | | Vending Machine Core、Plastic Water Drum | |
| `mile_end_workshop` | Alternator | Duct Tape、Tire Patch Kit | |
| `mile_end_refuge` | | Bandage | Painkillers |
| `rations` | Military Ration | | |
| `bunker_shallow` | Empty Ammo Crate、Gas Mask | Military Ration | |
| `bunker_mid` | Field Telephone、Pharmacy Bottles | Bandage、Road Flare、Chemical Lightstick | |
| `bunker_deep` | Military Radio Pack | Circuit Board Rack、First Aid Kit | Painkillers |

Orbit 的 market 表、Mile End 的零食區也加入 Instant Coffee 與 Canned Peaches。表裡寫的層級是這件物品在該表的層級，既有物品維持第 1 階段的層級。

### 不做

- Dispatcher Black Box 延後，等「前任派遣員遺骸」與中繼站工作單一起做。
- 依 [GDD](../../GDD.md) 排除油桶人與白影的偵測器，以及可充電的手電筒。

### 建議的 Codex 分工

依序或平行執行，每個任務各自的檔案不重疊；物資表統一放在最後一個任務，避免衝突。模型與圖示可以在各任務內做，也可以先另外做好再交給它們。

1. **治療**：治療系統（`player/player_consumables.gd` 一帶）、Bandage 與配方、First Aid Kit、Painkillers。測試：回血量與時間讀自物品定義、被打斷不消耗、滿血不能用、斷肢不恢復。
2. **照明**：Road Flare 與配方、Chemical Lightstick，以及黑影的光照判定。測試：點燃後的時間、丟出後繼續燒、範圍內的黑影會發狂。
3. **野外修補**：Duct Tape 與 Tire Patch Kit 的 H 維修、兩個配方，同步改 GDD 第 3 節與 RV 系統文件。測試：只修受損未毀的車板、輪胎與爆胎回滿、車要停住、不耗材料。
4. **食物**：三件食物與 Instant Coffee 的限時耐力效果。
5. **廢料與物資表**：17 件新廢料、Propane Tank 的爆炸、Raker remains 的產出、上面整張物資表、Circuit Board Rack 的 services 房擺放。測試：新場景都已登記、每件廢料有對應產出、物資表引用的場景都存在、同一種子結果相同。最後重新產生物品目錄，並更新 [POI](../systems/poi.md#site-loot-tables)、[物品](../systems/items.md)與[經濟](../systems/economy.md)文件。

每個任務完成後，用對應的試玩場交給使用者實機確認。

## 第 3 階段設備

野外設備通常已損壞。搬回車上後，以材料與電力修復，成本低於直接製作。每件設備都有較昂貴的製作配方，罕見的完好設備也會加入地堡大獎池。

| 設備 | 功能 |
|---|---|
| Solar Panel | 裝在車頂，引擎熄火時慢速充電 |
| Auxiliary Fuel Tank | 增加燃油容量 |
| Roof Searchlight | 裝在車頂，可調整照射方向 |
| Hand-crank Generator | 應急供電 |
| Winch | 脫困與拖運 |
| Camp Stove | 把食物煮成效果較好的版本 |

高階配方只使用數字材料，不要求實體關鍵零件。各設備的數值、損壞後的修復流程與 Winch 的物理行為，動工前要再討論。
