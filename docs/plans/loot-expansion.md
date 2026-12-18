# 物資與材料擴充

第 1 階段已實作並驗收，使用既有物品場景。第 2 階段已實作，27 件新物品已加入各地物資表，待試玩驗收。現行材料、配方及物資表見[經濟](../systems/economy.md)與 [POI](../systems/poi.md#site-loot-tables)。第 3 階段的絞盤已可自由裝卸及救車，其餘規則與數值提案待確認。

## 第 2 階段

共 27 個新物品場景：17 件新廢料、3 件治療品、2 件照明、2 件野外修補品、3 件食物；另外 Raker remains 只改產出。數值是起始提案，實作時對照第 1 階段的產量與配方成本微調，並在 commit 訊息寫出最後採用的數字。

### 每件新物品都要

- 場景根節點繼承 `Item`，用 `ItemDefinition`（食物用 `FoodDefinition`）寫名稱、尺寸、重量、耐久與 `scrap_yields`。名稱用下表的英文，必須唯一。
- 登記到 `core/save_scene_catalog.gd`，背包圖示登記到 `core/inventory_item_icons.gd`。程式要比對名稱的物品，在 `core/item_names.gd` 加常數。
- 模型：低模、低解析、冷灰低飽和、磨損。網路配發的物品（Field Telephone、Military Radio Pack、Military Ration 包裝）用冷戰年代的類比設備風格。模型與貼圖上不放可讀文字或提示，標籤做成磨損、無法辨識的樣子。
- 輪廓複雜的道具用 Codex ImageGen 做參考圖，再用 [影像轉 3D 流程](../guides/image-to-3d-workflow.md)製作。形狀簡單的道具與食品包裝可直接手做低模。
- 完成後跑 `uv run scripts/agent/item-index.py --write` 重新產生物品目錄。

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

玩家沒有自然回血。治療品使用後在目前的身體上恢復生命值。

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

車板的完整維修、重建與改型從平板施工。Duct Tape 可以徒手補一小段，規則已更新到 [GDD 第 3 節](../../GDD.md#section-3)與 [RV 系統](../systems/rv.md#damage-repair-and-tire-blowout)。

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

### 第 2 階段交付順序

1. **治療與食物**。共用手持消耗品流程，已實作，待[試玩](../../tests/playgrounds/loot_expansion_playground.tscn)。
2. **照明**。Road Flare 與配方、Chemical Lightstick，以及黑影的光照判定已實作，待[試玩](../../tests/playgrounds/loot_expansion_playground.tscn)。
3. **野外修補**。Duct Tape 與 Tire Patch Kit 的 H 維修、兩個配方和車體規則已實作，待[試玩](../../tests/playgrounds/loot_expansion_playground.tscn)。
4. **廢料與物資表**。17 件新廢料、Propane Tank 的爆炸、Raker remains 的產出、各場址物資表及 Circuit Board Rack 的 services 房擺放已實作。到[試玩場](../../tests/playgrounds/loot_expansion_playground.tscn)的 Salvage 場景確認搬運、拆解與爆炸。現行回收產出見[物品目錄](../systems/item-catalog.md)。

每個任務完成後，用對應的試玩場交給使用者實機確認。

## 第 3 階段設備

野外設備通常已損壞。搬回車上後，以材料與電力修復，成本低於直接製作。每件設備都有較昂貴的製作配方，罕見的完好設備也會加入地堡大獎池。

### 共用規則（提案，待確認）

- 一般物資表放停用的故障設備。故障設備沿用既有物品的搬運和固定操作，裝車後仍可修復。拆除支撐會讓設備掉落並停止功能。
- 車輛停穩且熄火時，對著固定在車上的設備按住 H。修復完成才一次扣除材料與電力，並將設備修滿。放開 H、離開目標、受傷、斷電或移車會取消當次工作。車上平板的 Equipment 頁可查看設備狀態。
- 一般場址的設備各有來源。地堡大獎的設備合計佔現有大獎抽選的 5%，抽中時產出一件完好設備，沿用現有的大件物資擺放與淨空檢查。
- 製作走既有合成站，成品為完好設備。配方只收數字材料。共用物品的場景、耐久與掛載欄位沿用現有機制。探照燈的開關與瞄準、拖繩連接和未完成的烹煮屬於暫時狀態，維持檢查點凍結政策，副油箱需驗證既有油量與容量欄位的載入結果。

### 設備功能與初始數值（提案，待確認）

| 設備 | 裝法與操作 | 試玩初值 | 故障品來源 |
|---|---|---|---|
| Solar Panel | 一車一件，固定在車頂外側。引擎熄火時向電池供電，日照強度和遮蔽決定產量 | 日照充足時發電 0.35 電力／秒，先供給每秒 0.15 的待機負載 | Mile End 工坊、Orbit 貨運區 |
| Auxiliary Fuel Tank | 一車一件，沿用現有加油孔與共用油量。超過車身原容量時，須先把油用到原容量以內才能手動拆下。設備掉落或失效時，上限以內的油量保留，多出的油流失 | 油箱上限 +30，相當於一個汽油罐 | 道路殘骸、Mile End 工坊 |
| Roof Searchlight | 固定在車頂外側。從平板開關及調整水平與俯仰角度，光束照到黑影時沿用既有光照判定 | 35 m 光束，耗電 0.30／秒 | 檢查站、巨型避難所 services 房 |
| Hand-crank Generator | 車停穩且熄火時，對裝好的設備按住 E，直接替插槽上可用的電池充電，空電池也能起充 | 發電 1.0／秒，放手即停止 | 棚屋、民用避難所 |
| Camp Stove | 固定在車內，手持 Canned Food 或 Military Ration 對爐具按住 E。完成時將手上的一份食物換成熱食，沿用原有進食流程 | 每份 6 秒，耗電 1，熱食保留原效果並多回 10 SAN | 營地、Orbit 廚房 |
| Winch | 沿用一般大型設備的自由放置，可裝多台。已能掛到可靠錨點拉 RV。後續再讓玩家把鬆散的大型物品拉向 RV。按住 E 才收線，拖運時先拉手煞車。翻覆後用既有 Recovery Jack 扶正 | 繩長 12 m，收線 0.5 m／秒，耗電 0.8／秒 | 道路殘骸、地堡中段 |

[世界重構第 4.5 階段](world-generation-overhaul.md#第-45-階段驗收)已在 Open 預裝[絞盤](../systems/rv.md#winch-recovery)用於救車。已接入裝卸、工作台製作及回收。道路殘骸和地堡中段的稀有物資暫時提供完好絞盤，待共用修復可用後再改成故障品。拖物尚未開放。

絞盤只在繩索拉緊時施加有上限的拉力，車與物品保留正常碰撞。放手停止收線並保留掛接，繩路受阻、失去錨點、設備拆落或斷電時自動釋放。首版拖運目標為大型物資，例如油桶或拆下的引擎。試玩場用斜坡脫困和拖物上坡兩種情境校正拉力及收線速度。

### 成本初值（提案，待確認）

| 設備 | 製作材料 | 製作耗電與時間 | 修復材料 | 修復耗電與時間 |
|---|---|---|---|---|
| Solar Panel | Metal Parts 8、Electronic Scrap 14、Rubber & Plastic 4 | 6 電力、15 秒 | Metal Parts 3、Electronic Scrap 5 | 2 電力、6 秒 |
| Auxiliary Fuel Tank | Metal Parts 16、Rubber & Plastic 6 | 4 電力、12 秒 | Metal Parts 6、Rubber & Plastic 2 | 1.5 電力、6 秒 |
| Roof Searchlight | Metal Parts 8、Electronic Scrap 10、Rubber & Plastic 4 | 5 電力、12 秒 | Metal Parts 3、Electronic Scrap 4 | 2 電力、6 秒 |
| Hand-crank Generator | Metal Parts 10、Electronic Scrap 6、Rubber & Plastic 2 | 4 電力、10 秒 | Metal Parts 4、Electronic Scrap 2 | 1.5 電力、6 秒 |
| Camp Stove | Metal Parts 10、Electronic Scrap 4、Rubber & Plastic 2 | 3 電力、10 秒 | Metal Parts 4、Electronic Scrap 2 | 1 電力、6 秒 |
| Winch | Metal Parts 22、Electronic Scrap 8、Rubber & Plastic 4 | 7 電力、18 秒 | Metal Parts 8、Electronic Scrap 3 | 2.5 電力、8 秒 |

### 交付順序（提案，待確認）

1. **設備修復與充電。** 先做手搖發電機、太陽能板與共用修復。用試玩場確認帶回故障品、修復、空電池起充、日照與遮蔽。
2. **油箱、探照燈與營地爐。** 分別確認加油及拆卸、瞄準與黑影反應、烹煮中斷及進食。每件設備在所屬批次完成物資表、合成配方及物品目錄。
3. **絞盤。** 驗證固定錨點脫困、鬆散貨物拖運、繩路受阻和斷電釋放。完成六件設備的地堡獎池及整體試玩。
