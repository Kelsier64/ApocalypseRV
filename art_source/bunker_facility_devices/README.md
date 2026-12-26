# 地堡壁掛設備

[建模腳本](build.py)以公尺為單位，依場景的右、上、朝房內三個方向描述零件。輸出時轉為 Blender 的 Z 朝上。每個可動件的原點都在場景運動節點上。[封裝腳本](pack.gd)從既有的地堡接線盒取得琺瑯、鐵及鋅的材質，讓新零件沿用相同的磨損漆面貼圖與投影尺度。

| 場景 | 安裝面與動作 |
| --- | --- |
| 通風扇 | 背板貼牆；圓形護網固定在外框上。五片沖壓扇葉與輪轂共用 `Rotor` 的轉軸。 |
| 擴音喇叭 | 號角經兩側支架接到背板。側盒的燈座固定，`Activity` 控制發亮的燈罩。 |
| 終端螢幕 | 弧面玻璃藏在雙層邊框後方。`Display` 使用場景內的螢幕材質，亮房與暗房沿用各自的發光設定。 |
| 漏水管 | 兩段法蘭夾住墊圈，管鞍固定在背板上。`Collar` 的開口束帶可以上下移動；`Clamp` 的 U 形管夾在落地時平放。 |

## Environmental hazards

Run the Blender builder and Godot packer below with `-- steam_pipe broken_cable hanging_wire collapse` to rebuild the four hazards. The cable export includes the shallow pool and contact ripples. The pipe and broken concrete use their authored mesh for static collision. Electrical housings have box collision and the exposed leads use contact damage. See [bunker sounds](../../assets/audio/bunker_hazards/README.md) for recordings and the command to render the hazard cues and generator loop.

## Standby generator

The floor unit shares the junction box enamel, cast iron and zinc finishes. Its runner-mounted tray supports the engine, finned alternator, battery hatch and tank. To rebuild only this unit, pass `-- generator` as the final arguments to Blender and to the Godot pack script. The packer writes the standby generator mesh and collision in the same directories as the wall devices.

## Alarm

Pass `-- alarm_sensor alarm_box` to the Blender builder and the packer to rebuild the corridor sensor and the floor's switch box. The sensor head and the box lever are separate meshes on their own pivots. [alarm_audio.py](alarm_audio.py) synthesizes the horn loop.

## 重建順序

從專案根目錄依序執行以下命令。`$godot` 指向專案指定版本的執行檔。

```powershell
$blender = 'C:\Program Files\Blender Foundation\Blender 5.2\blender.exe'
$godot = 'C:\Users\evan4\AppData\Local\Programs\Godot\Godot.exe'
& $blender --background --factory-startup --python-exit-code 1 --python art_source/bunker_facility_devices/build.py
Start-Process $godot -ArgumentList '--headless --path . --import' -WindowStyle Hidden -Wait
Start-Process $godot -ArgumentList '--headless --path . --script res://art_source/bunker_facility_devices/pack.gd' -WindowStyle Hidden -Wait
```

1. Blender 在匯出前呼叫[共用網格稽核](../../scripts/blender/asset_audit.py)，檢查裝配後的尺寸、零件接合、UV 與三角面。管夾與水滴各自檢查。報告與五個中間 GLB 放在 `.godot/facility-work/`。
2. Godot 匯入專案材質與腳本。在首次建立的工作目錄中，請等匯入結束再封裝。
3. 封裝產生十一個[正式網格](../../assets/models/bunker_facility_devices/)，並用簡化的固定殼體重建發電機、風扇、號角與管件的[靜態碰撞](../../world/poi_kit/furniture/bunker/collision/)。這些碰撞以原碰撞節點為座標基準。終端沿用機殼盒形碰撞，管座也保有獨立的盒形碰撞。[場景](../../world/poi_kit/furniture/bunker/)負責擺放、畫面貼圖、聲源與事件動作。
