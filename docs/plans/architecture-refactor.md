# 架構重構計畫

| 狀態 | 盤點完成，測試基準已全綠，擬真操控分支已合回 main，小清理已完成 |
|---|---|
| 前提 | 完整測試全綠、`codex/rv-handling-rollover` 合回 main（皆已達成）；之後每個切片直接在 main 上提交 |
| 痛點 | 高層設計不清、大檔案難改、agent 容易迷路且耗 token、執行效能 |

[計畫總覽](README.md) · [技術架構](../../architecture.md) · [程式碼規範](../guides/codebase.md)

本文件整理 2026-11-16 的三份唯讀盤點，並補上執行效能實測。行號會漂移，動手前先對照程式。

## 現況

- **模組沒有分層。** `core/`、`props/`、`equipment/`、`rv/`、`player/`、`enemies/`、`world/` 互相引用；`core/` 本該是底層，卻因存檔驗證與快照轉換（`core/checkpoint_schema.gd`、`core/item_state.gd`、`core/world_actor_snapshot.gd`）反向依賴各遊戲模組。
- **存檔協調放在 `rv/`。** `Checkpoint` autoload（`rv/checkpoint.gd`）負責整個世界的保存與還原，觸及每個模組。存檔開發凍結到專案後期，見 CLAUDE.md Hard Rule 3。
- **基底類別承擔子類別的行為。** `Monster`（`enemies/monster.gd`）四個子類別中，只有 Raker 與 Crawler 用到攀爬、選敵、導航與登車；BarrelMan 與 SlenderSpeaker 覆寫 `_physics_process` 且不呼叫 super，只用到基底很小的一部分。外部真正依賴的介面只有 `is_dead`、`take_damage`、`current_health`、`receive_vehicle_body_contact` 與群組。
- **RV 車殼程式分散在兩個資料夾。** `rv/structure_slots.gd`、`rv/battery_socket.gd` 在 `rv/`，`equipment/rv_panel.gd`、`rv_door.gd`、`rv_ladder.gd` 在 `equipment/`。
- **手動登錄清單重複。** 新增一件物品要改 `core/save_scene_catalog.gd`、`core/inventory_item_icons.gd`、`core/item_names.gd`、`equipment/rv_terminal_presenter.gd`，有自訂狀態再加 `core/item_state.gd` 與 `rv/vehicle_snapshot.gd`。新增配方要在 `equipment/recipe_catalog.gd` 手動 preload；新增 POI 要登錄在 `world/poi_config.gd`。

## 大檔案拆分縫

依「共用變數少、測試覆蓋夠」排序。共用變數是粗略的字詞比對，不是讀寫分析。

| 檔案 | 切片 | 乾淨度 | 測試覆蓋 |
|---|---|---|---|
| `equipment/tablet_ui.gd` | 已完成：與 `training_terminal_ui.gd` 共用[終端元件工廠](../../equipment/terminal_components.gd) | 乾淨 | [無頭 UI 測試](../../tests/test_terminal_ui.gd)比對兩套終端的結構指紋 |
| `rv/chassis.gd` | [RVImpact](../../rv/impact.gd) 抽取完成。元件負責車身接觸、樹木與怪物撞擊、懸吊取樣及撞擊結算。Chassis 轉接物理回呼與對外介面 | 沿用 drivetrain／crash_damage 的元件模式 | [撞擊迴歸測試](../../tests/test_rv_impact.gd) 涵蓋倒樹、保留速度與損傷、怪物接觸參數及落地懸吊損傷 |
| `enemies/slender_speaker/slender_speaker.gd` | 已將抓取掃掠、手臂定位、提舉與處決拆入 [RefCounted helper](../../enemies/slender_speaker/slender_speaker_grab.gd)，沿用 `update(actor, delta)` | 中等 | `test_slender_speaker_acquisition` 直接使用 helper 操作抓取與處決，保留原有斷言 |
| `enemies/monster.gd` | 選敵併入既有的 `enemies/combat_targeting.gd` | 中等 | 偏薄；先補選敵測試 |
| `player/player.gd` | 爬梯抽成 `PlayerLadder` | 中等 | `test_moving_rv_climbing`、`test_item_player`、`test_pistol` |

暫緩：`monster.gd` 的攀爬與導航、SlenderSpeaker 的存活與重新定位、`player.gd` 的生命與死亡。三者都糾纏且覆蓋很少或沒有。

## 需要先決定的大改

以下都屬於大型架構變更，動手前要先問使用者：

- `Monster` 拆成只有共用介面的薄基底，加上給 Raker／Crawler 的地面怪物類別。
- `core/` 只留純規則與常數，存檔驗證與快照搬到獨立的保存層；存檔凍結到專案後期，這項要等凍結解除才能做。
- RV 車殼模組集中到一個資料夾。
- 物品、配方與 POI 的名稱、圖示、場景路徑收斂到定義資源或單一產生的目錄。

## 執行效能

以下為 `8c059349` 的實測。Windows（Ryzen AI 9 HX 370、RTX 4060 Laptop）、Godot 4.7.2、seed 42。各條件重複三次，表列各次中位數的中位數。CPU 使用 headless、Jolt、60 Hz 邏輯刻。GPU 使用視窗 1024×720、Vulkan Forward+、VSync 關、MSAA／SSAO 關、體積霧開。GPU 取畫面首尾時間戳與各 viewport 統計。量測使用暫時的 1,024 筆 GPU 時間戳容量。

表中三項怪物最佳化以[怪物基準](../../scripts/benchmark_monsters.gd)重測。保留原量測的硬體與 CPU 設定，以 `4ce76b8c` 為改動前基準。同一工作階段交替跑改動前後各三次，每次取 120 筆樣本的中位數，表列三次中位數的中位數。

| 假設 | 位置 | 量測條件 | 中位數 | 判定 |
|---|---|---|---|---|
| SlenderSpeaker 的抓取掃掠、腳掌接觸與手臂 IK | `slender_speaker.gd`、`slender_speaker_foot_contact.gd`、`slender_speaker_arm_ik.gd` | 平地一隻，定點玩家，直接進入抓取 | 巡邏 **0.180 ms/刻**，抓取 **0.433 ms/刻**。抓取 34 次掃掠呼叫/刻，每次可發出 1–3 筆物理查詢。本次巡邏未觸發腳掌掃掠 | 實際成本，抓取 **第 9** |
| 夜視、手持物品與後照鏡增加 viewport | `world/night_vision_effect.gd`、`player/player_first_person_carry.gd`、`rv/vehicle_mirrors.gd` | [視窗基準](../../scripts/benchmark_night_rendering.gd)，測試世界 22:00，固定駕駛視角比較關閉、夜視、夜視加三鏡、再持手電筒。另做站立對照 | 駕駛全幀 GPU **1.172 → 1.685 → 2.585 → 2.603 ms**。主夜視參考 **0.484 ms GPU**。站立空手／持物 **1.652／1.807 ms GPU**，獨立持物 viewport 約 **0.24 ms**，駕駛持物不啟用此 viewport | 實際成本，整組 **第 7** |
| chunk 生成的碰撞、導航幾何與鄰近 POI 取樣阻塞主執行緒 | `world/chunk_generator.gd`、`world/world_generator.gd` | [串流基準](../../scripts/benchmark_streaming.gd)，冷啟三次，band 0／3，停用動態生成 | `8c059349` 峰值 **148.6／54.0 ms**，生成 CPU 約 **975／1179 ms**，band 0 導航切片 **20.2 ms**。由 `36a53ef1` 重測，峰值 **271.60／96.85 → 105.35／66.77 ms**，主執行緒累計 **2059.38／2148.40 → 596.35／585.75 ms**，背景工作累計 **883.51／1745.61 ms**。場景就緒 **2803.01／3006.01 → 1816.67／2921.35 ms**，雙導航就緒 **4136.04／4431.96 → 3060.04／4167.45 ms** | 實際成本 **第 1**。保留地面與 Megashelter 外觀陣列背景作業、切片提交及入口目錄查核。剩餘尖峰為接收站實例化和地面碰撞。直接展開碰撞面會改變指紋，已撤回 |
| `LocalLights` 的 `node_added` 回呼增加 chunk 生成成本 | `core/local_lights.gd` | `95dc2775` 的[串流基準](../../scripts/benchmark_streaming.gd)，沿用上述 CPU 設定與 band 0／3，停用動態生成。每批交替以獨立程序冷啟，開關各三次。在相同 Windows 工作階段反轉起始順序重測 | 停用 → 啟用，單位 ms。首批峰值 **178.90／81.83 → 211.12／88.36**，生成 CPU 總計 **1165.46／1856.02 → 1282.50／1980.84**。複測峰值 **175.79／71.70 → 187.86／92.02**，生成 CPU 總計 **1408.26／2014.67 → 1273.49／2040.28** | 配對差值隨批次與 band 變動，band 0 生成 CPU 總計的差值在複測反向。成本落在本次量測波動內，保留回呼 |
| 怪物追逐時 `ItemDetour.direction` 建立 shape query 與路線 | `enemies/item_detour.gd`、`enemies/monster.gd` | 16 隻 Raker，同時測空路、每隻一個擋路的固定 Item | 空路 **0.1225 → 0.1550 ms/刻**，已有繞路 **0.7485 → 0.5940 ms/刻**，同刻初次建路 **8.5740 → 5.9725 ms** | 共用單次建路的查詢參數、重疊及支撐查詢結果。沿用原本的路徑選擇與建路時機，仍可量到同步建路尖峰 |
| 怪物掃描玩家及傷害群組，遠處仍執行 | `enemies/monster.gd` | 16 隻遠處 Raker、1 玩家、1 台 RV，量三個候選方法及整個回呼 | 掃描組合 **0.292 ms/刻**，閒逛物理回呼 **1.61 ms/刻** | 實際成本 **第 6** |
| 偽裝油桶人每刻兩次重疊查詢，定期取樣 RV 碰撞表面 | `enemies/barrel_man.gd` | 12 隻保持偽裝、1 台 RV。每次同步取樣前清空 RV 形狀清單快取 | 重疊查詢 **0.2980 → 0.2860 ms/刻**，同步表面取樣 **7.3570 → 1.3510 ms/次** | 共用 RV 形狀清單，場景樹異動時失效，取樣時讀取即時變換與啟用狀態 |
| 撞樹使鄰帶重新解析及烘焙導航 | `world/terrain/tree_impact.gd`、`world/chunk_generator.gd` | 原測試同刻重建已就緒的 band 0、1。[撞樹基準](../../scripts/benchmark_tree_impact.gd) 在相同兩帶實際撞倒接縫樹幹，冷啟三次 | `8c059349` 主執行緒 **79.3 ms**，兩帶導航重新發佈 **764 ms**。由 `36a53ef1` 重測，主迴圈最長幀 **175.68 → 13.15 ms**，雙帶重新發佈 **2016.01 → 1518.87 ms**（含 0.35 秒合併計時） | 實際成本 **第 2**。保留來源快取，只移除倒樹三角形，再背景烘焙兩種導航。`-- --verify` 確認兩帶的結果與重新解析一致 |
| 下雨時掃描遮蔽物、上傳參數並做遮蔽射線 | `world/weather_rain.gd` | 固定玩家相機、地面及 RV，乾燥／全強度大雨，覆蓋快取暖機後 | **0.006 → 1.166 ms/刻**，大雨中位 **393 射線/刻**，提交 73,728 個雨滴 | 實際成本 **第 8** |
| 黑影定期收集世界燈具 | `core/apparition_light_exposure.gd` | 模擬 band 0–3，共 12,681 個子節點與 31 盞有效燈 | **6.5590 → 0.0585 ms/次**，約每 0.1 秒一次，攤至 60 Hz 為 **1.0932 → 0.0098 ms/刻** | 點光源與聚光燈隨場景進出群組，查找仍依觀察者的場景範圍、World3D 與燈具狀態篩選 |
| 霧材質／FogVolume、路燈與車燈陰影及破壞碎片的夜間繪製 | `world/chunk_generator.gd`、`world/terrain/forest_fog.gd`、`world/roadside_kit/streetlight.gd`、`rv/panel_damage_effect.gd` | 同一視窗基準加 `-- --main-count`。主世界 22:00、道路 145.1 m，固定視角，五個 band、車體完整 | 主 viewport **500** 可見／**161** 陰影 draw calls，全畫面 **1,205**。切換 53 個 FogVolume 與 48 個局部陰影旗標，全幀 GPU **1.243 → 1.154 ms**，draw calls 持平 | 此視角可忽略。碎片與材質配置未獨立量測 |

順位按各條件的單次尖峰或每幀成本排列。同步建路、RV 走訪以及雙帶重建採集中負載。CPU 怪物與雨使用平地夾具，場景計時用 Godot 內建監視器或單調計時器。物件清理另見 [ISSUES.md](../../ISSUES.md#normal-dynamic-objects-are-not-removed-at-a-distance)。

分支重測沿用同一 CPU、Godot 4.7.2、seed 42 及 headless 設定。串流用 `-- --fingerprint --profile-streaming` 重複冷啟三次。地形、場址與外觀、碰撞，以及一般與巨人導航指紋均與對照一致。場景就緒為 `ChunkGenerator.generate` 回傳時間，導航就緒含兩張導航圖發佈。背景工作時間為地面與外觀任務的經過時間總和，任務可與主執行緒重疊。

**測試時間。** `uv run scripts/test.py` 每個測試開一個無頭 Godot 程序，本機預設逾時 240 秒。先前將取樣契約拆出後，`test_streaming_generation` 約 70 秒。本次分段計時中，原本的 `test_promo_world` 和 `test_world_contracts` 都達到 240 秒。宣傳測試在 T1 前用掉 150.2 秒，T1 至 T3 再用 70.7 秒。世界契約的主要耗時為地形與大氣（117.5 秒）、世界細節（53.3 秒）、離路場址（47.1 秒）與 Megashelter 外觀（拆分後測得 46.4 秒）。拆分後以 `--test-filter` 實測 `test_promo_world` 122.0 秒、`test_promo_trailer` 98.3 秒、`test_world_contracts` 138.7 秒、`test_world_terrain` 86.3 秒。共用機器上的其他程序可能拉長計時。之後再接近上限時，先量各階段再拆，維持現有逾時設定。

## 建議順序

1. ~~修好兩個失敗的測試，跑出全綠基準。~~ 完成：2026-11-16 完整測試 24 項全過（`7ada89e` 加上未提交的拆分）。`test_rv_resource_cycle` 已被先前的提交修好；壞掉的 `tests/slender_speaker_bend_review.*` 已刪除，它繼承的 workshop 腳本從未入庫，會讓匯入失敗。
2. ~~合併 `codex/rv-handling-rollover` 回 main。~~ 完成：2026-11-16 快轉合併。擬真操控的試玩驗收沒有先做，仍列在[擬真操控計畫](rv-handling-rollover.md)的未結項目。
3. 終端元件工廠、RV 撞擊元件、SlenderSpeaker 抓取與處決切片皆已完成。
4. 大改逐項提案，使用者同意後再排。
