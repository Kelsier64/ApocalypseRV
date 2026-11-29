# 物資與材料擴充

第 1 階段已實作，使用既有物品場景。現行材料、配方及物資表見[經濟](../systems/economy.md)與 [POI](../systems/poi.md#site-loot-tables)。以下設計已定案，尚未動工。

## 第 2 階段新廢料

每件新廢料都要有模型、背包圖示與存檔登錄。加號表示相對產量。

| 物品 | 回收材料與規則 |
|---|---|
| Corroded Car Battery | Chemicals ++、Metal Parts + |
| Alternator | Electronic Scrap +、Metal Parts ++ |
| Seat Cushion | Rubber & Plastic ++ |
| Cracked Headlight | Electronic Scrap +、Rubber & Plastic + |
| Bald Tire | Rubber & Plastic +++ |
| Extension Cord | Electronic Scrap +、Rubber & Plastic + |
| Cleaning Supplies Jug | Chemicals ++ |
| Propane Tank | Unrefined Fuel ++，爆炸規則沿用油桶 |
| Plastic Water Drum | 大型，Rubber & Plastic +++ |
| Field Telephone | Electronic Scrap ++ |
| Empty Ammo Crate | Metal Parts ++ |
| Gas Mask | Rubber & Plastic +、Chemicals + |
| Military Radio Pack | Electronic Scrap +++ |
| Circuit Board Rack | 大型，Electronic Scrap ++++，限地堡深層與巨型避難所機房 |
| Pharmacy Bottles | Chemicals +++ |
| Cash Register | Electronic Scrap ++ |
| Vending Machine Core | 大型，Metal Parts +++、Electronic Scrap + |
| Raker remains | Unknown Material ++ |

## 第 2 階段功能性物品

- **治療**：Bandage 可製作。First Aid Kit 和 Painkillers 只能搜到。像進食一樣長按使用，中斷時不消耗物品；完成後在數秒內恢復生命值。斷肢只會隨換新身體復原。
- **Road Flare** 可投擲照明，照到黑影仍會激怒它。
- **Chemical Lightstick** 提供微光，無需電池。
- **Duct Tape** 能在野外小幅修補車身板件。
- **Tire Patch Kit** 用於修補輪胎。
- **Military Ration** 大幅恢復飽食度。
- **Canned Peaches** 恢復 SAN。
- **Instant Coffee** 加快耐力恢復。
- **Dispatcher Black Box** 從前任派遣員遺骸搜得。先回收為 Electronic Scrap，之後用於中繼站工單。
- 依 [GDD](../../GDD.md) 排除油桶人與白影的偵測器，以及可充電手電筒。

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

高階配方只使用數字材料，不要求實體關鍵零件。
