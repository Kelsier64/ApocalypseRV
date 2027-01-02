> 此檔案由程式產生，請勿手動編輯。請執行 `uv run scripts/agent/item-index.py --write` 重新產生。

# 物品目錄

「設備」欄對應 `ItemDefinition.requires_rv_connection`：用設備的搬運姿勢，生成在 RV 上時自動固定；不代表離開 RV 就不能運作。

## 設備

| 名稱 | 場景路徑 | 尺寸 | 重量（kg） | 耐久度 | 設備 | 配方 | 回收產出 | 可存檔 | 有圖示 |
| --- | --- | --- | ---: | ---: | --- | --- | --- | --- | --- |
| Battery socket | res://rv/battery_socket.tscn | 大型 | 10.0 | 120.0 | 是 | — | 2.0 × Metal Parts | 是 | 是 |
| Bed | res://equipment/bed.tscn | 大型 | 24.0 | 120.0 | 是 | rv_bunk（材料 6 × Metal Parts、耗電 2.0、6.0 秒） | 2.0 × Metal Parts | 是 | 是 |
| Cabin light strip | res://equipment/cabin_light_strip.tscn | 大型 | 1.5 | 120.0 | 是 | — | 2.0 × Metal Parts | 是 | 是 |
| Camp Chair | res://equipment/rest_chair.tscn | 大型 | 7.0 | 60.0 | 是 | rest_chair（材料 3 × Metal Parts, 2 × Rubber & Plastic、耗電 1.0、4.0 秒） | 1.0 × Metal Parts, 1.0 × Rubber & Plastic | 是 | 是 |
| Charging Dock | res://equipment/charging_dock.tscn | 小型 | 2.5 | 60.0 | 是 | charging_dock（材料 6 × Electronic Scrap, 4 × Metal Parts, 2 × Rubber & Plastic、耗電 2.0、8.0 秒） | 2.0–3.0 × Electronic Scrap, 1.0–2.0 × Metal Parts | 是 | 是 |
| Crafting Station | res://equipment/crafting_station.tscn | 大型 | 25.0 | 120.0 | 是 | — | 2.0 × Metal Parts | 是 | 是 |
| Dispatch Screen | res://equipment/dispatch_screen.tscn | 大型 | 7.5 | 120.0 | 是 | dispatch_screen（材料 3 × Electronic Scrap, 2 × Metal Parts、耗電 1.0、4.0 秒） | 2.0 × Metal Parts | 是 | 是 |
| Dispatch Speaker | res://equipment/dispatch_speaker.tscn | 大型 | 4.2 | 120.0 | 是 | dispatch_speaker（材料 2 × Electronic Scrap, 2 × Metal Parts、耗電 1.0、4.0 秒） | 2.0 × Metal Parts | 是 | 是 |
| Driver Seat | res://equipment/driver_seat.tscn | 大型 | 1.0 | 120.0 | 是 | — | 2.0 × Metal Parts | 是 | 是 |
| Fuel inlet | res://equipment/fuel_port.tscn | 大型 | 8.0 | 120.0 | 是 | — | 2.0 × Metal Parts | 是 | 是 |
| Interior roof ladder | res://equipment/roof_ladder.tscn | 大型 | 18.0 | 120.0 | 是 | — | 2.0 × Metal Parts | 是 | 是 |
| Item storage box | res://equipment/item_box.tscn | 大型 | 30.0 | 120.0 | 是 | — | 2.0 × Metal Parts | 是 | 是 |
| Plant Pot | res://equipment/plant_pot.tscn | 小型 | 5.0 | 60.0 | 是 | plant_pot（材料 4 × Rubber & Plastic、耗電 0.6、4.0 秒） | 2.0 × Rubber & Plastic | 是 | 是 |
| Recycling Scrapper | res://equipment/scrapper.tscn | 大型 | 80.0 | 120.0 | 是 | — | 2.0 × Metal Parts | 是 | 是 |
| Side door ladder | res://equipment/side_door_ladder.tscn | 大型 | 12.0 | 120.0 | 是 | — | 2.0 × Metal Parts | 是 | 是 |
| Survey Antenna | res://equipment/survey_antenna.tscn | 大型 | 6.0 | 100.0 | 是 | — | 1.0 × Electronic Scrap, 1.0 × Metal Parts | 是 | 是 |
| Tablet Screen | res://equipment/tablet_screen.tscn | 大型 | 5.0 | 120.0 | 是 | — | 2.0 × Metal Parts | 是 | 是 |
| Training Terminal | res://equipment/training_terminal.tscn | 小型 | 5.0 | 120.0 | 是 | — | 2.0 × Metal Parts | 是 | 是 |
| Winch | res://equipment/recovery_winch.tscn | 大型 | 25.0 | 120.0 | 是 | recovery_winch（材料 8 × Electronic Scrap, 22 × Metal Parts, 4 × Rubber & Plastic、耗電 7.0、18.0 秒） | 3.0 × Electronic Scrap, 8.0 × Metal Parts | 是 | 是 |

## 食物

| 名稱 | 場景路徑 | 尺寸 | 重量（kg） | 耐久度 | 設備 | 配方 | 回收產出 | 可存檔 | 有圖示 |
| --- | --- | --- | ---: | ---: | --- | --- | --- | --- | --- |
| Beef Jerky | res://props/food/beef_jerky.tscn | 小型 | 0.15 | 40.0 | 否 | — | — | 是 | 是 |
| Canned Food | res://props/food/canned_food.tscn | 小型 | 0.4 | 40.0 | 否 | — | — | 是 | 是 |
| Canned Peaches | res://props/food/canned_peaches.tscn | 小型 | 0.4 | 40.0 | 否 | — | — | 是 | 是 |
| Energy Bar | res://props/food/energy_bar.tscn | 小型 | 0.08 | 40.0 | 否 | — | — | 是 | 是 |
| Instant Coffee | res://props/food/instant_coffee.tscn | 小型 | 0.1 | 30.0 | 否 | — | — | 是 | 是 |
| Military Ration | res://props/food/military_ration.tscn | 小型 | 0.6 | 40.0 | 否 | — | — | 是 | 是 |
| Tomatoes | res://props/food/tomatoes.tscn | 小型 | 0.4 | 20.0 | 否 | — | — | 是 | 是 |

## 回收物

| 名稱 | 場景路徑 | 尺寸 | 重量（kg） | 耐久度 | 設備 | 配方 | 回收產出 | 可存檔 | 有圖示 |
| --- | --- | --- | ---: | ---: | --- | --- | --- | --- | --- |
| Alternator | res://props/scavenge_loot/alternator.tscn | 小型 | 6.0 | 60.0 | 否 | — | 1.0–2.0 × Electronic Scrap, 2.0–3.0 × Metal Parts | 是 | 是 |
| Bald Tire | res://props/scavenge_loot/bald_tire.tscn | 小型 | 9.0 | 65.0 | 否 | — | 4.0–5.0 × Rubber & Plastic | 是 | 是 |
| Bent Steel Plate | res://props/scavenge_loot/bent_steel_plate.tscn | 小型 | 6.0 | 100.0 | 否 | — | 4.0–5.0 × Metal Parts | 是 | 是 |
| Broken Pipe Elbow | res://props/scavenge_loot/broken_pipe_elbow.tscn | 小型 | 5.0 | 100.0 | 否 | — | 2.0–3.0 × Metal Parts | 是 | 是 |
| Broken Shortwave Radio | res://props/scavenge_loot/broken_shortwave_radio.tscn | 小型 | 2.0 | 100.0 | 否 | — | 2.0–3.0 × Electronic Scrap | 是 | 是 |
| Cash Register | res://props/scavenge_loot/cash_register.tscn | 小型 | 8.0 | 65.0 | 否 | — | 2.0–3.0 × Electronic Scrap, 1.0 × Metal Parts | 是 | 是 |
| Circuit Board Rack | res://props/scavenge_loot/circuit_board_rack.tscn | 大型 | 25.0 | 100.0 | 否 | — | 6.0–8.0 × Electronic Scrap, 1.0–2.0 × Metal Parts | 是 | 是 |
| Cleaning Supplies Jug | res://props/scavenge_loot/cleaning_supplies_jug.tscn | 小型 | 2.0 | 35.0 | 否 | — | 2.0–3.0 × Chemicals | 是 | 是 |
| Copper Wire Spool | res://props/scavenge_loot/copper_wire_spool.tscn | 小型 | 3.0 | 100.0 | 否 | — | 2.0–3.0 × Electronic Scrap, 1.0–2.0 × Metal Parts | 是 | 是 |
| Corroded Car Battery | res://props/scavenge_loot/corroded_car_battery.tscn | 小型 | 14.0 | 65.0 | 否 | — | 2.0–3.0 × Chemicals, 1.0–2.0 × Metal Parts | 是 | 是 |
| Cracked Headlight | res://props/scavenge_loot/cracked_headlight.tscn | 小型 | 1.5 | 30.0 | 否 | — | 1.0 × Electronic Scrap, 1.0–2.0 × Rubber & Plastic | 是 | 是 |
| Dented Paint Bucket | res://props/scavenge_loot/dented_paint_bucket.tscn | 小型 | 1.5 | 100.0 | 否 | — | 1.0–2.0 × Chemicals, 1.0–2.0 × Rubber & Plastic | 是 | 是 |
| Discarded Electric Iron | res://props/scavenge_loot/discarded_electric_iron.tscn | 小型 | 2.5 | 100.0 | 否 | — | 1.0–2.0 × Electronic Scrap, 1.0–2.0 × Metal Parts | 是 | 是 |
| Empty Ammo Crate | res://props/scavenge_loot/empty_ammo_crate.tscn | 小型 | 3.0 | 60.0 | 否 | — | 2.0–3.0 × Metal Parts | 是 | 是 |
| Enamel Kettle | res://props/scavenge_loot/enamel_kettle.tscn | 小型 | 1.0 | 100.0 | 否 | — | 1.0–2.0 × Metal Parts | 是 | 是 |
| Extension Cord | res://props/scavenge_loot/extension_cord.tscn | 小型 | 1.0 | 30.0 | 否 | — | 1.0–2.0 × Electronic Scrap, 1.0–2.0 × Rubber & Plastic | 是 | 是 |
| Field Ladle | res://props/scavenge_loot/field_ladle.tscn | 小型 | 0.4 | 100.0 | 否 | — | 1.0 × Metal Parts | 是 | 是 |
| Field Pot | res://props/scavenge_loot/field_pot.tscn | 小型 | 2.5 | 100.0 | 否 | — | 2.0–3.0 × Metal Parts | 是 | 是 |
| Field Telephone | res://props/scavenge_loot/field_telephone.tscn | 小型 | 2.0 | 45.0 | 否 | — | 2.0–3.0 × Electronic Scrap | 是 | 是 |
| Gas Mask | res://props/scavenge_loot/gas_mask.tscn | 小型 | 1.0 | 30.0 | 否 | — | 1.0 × Chemicals, 1.0–2.0 × Rubber & Plastic | 是 | 是 |
| Industrial Valve | res://props/scavenge_loot/industrial_valve.tscn | 小型 | 5.0 | 100.0 | 否 | — | 2.0–3.0 × Metal Parts | 是 | 是 |
| Medical Supply Tin | res://props/scavenge_loot/medical_tin.tscn | 小型 | 2.0 | 100.0 | 否 | — | 2.0–3.0 × Chemicals | 是 | 是 |
| Military Radio Pack | res://props/scavenge_loot/military_radio_pack.tscn | 小型 | 6.0 | 60.0 | 否 | — | 4.0–5.0 × Electronic Scrap | 是 | 是 |
| Old Exhaust Muffler | res://props/scavenge_loot/old_exhaust_muffler.tscn | 小型 | 4.5 | 100.0 | 否 | — | 2.0–3.0 × Metal Parts | 是 | 是 |
| Pharmacy Bottles | res://props/scavenge_loot/pharmacy_bottles.tscn | 小型 | 1.0 | 30.0 | 否 | — | 4.0–5.0 × Chemicals | 是 | 是 |
| Plastic Water Drum | res://props/scavenge_loot/plastic_water_drum.tscn | 小型 | 8.0 | 70.0 | 否 | — | 5.0–7.0 × Rubber & Plastic | 是 | 是 |
| Propane Tank | res://props/scavenge_loot/propane_tank.tscn | 小型 | 10.0 | 85.0 | 否 | — | 3.0–5.0 × Unrefined Fuel | 是 | 是 |
| Rusted Brake Drum | res://props/scavenge_loot/rusted_brake_drum.tscn | 小型 | 6.0 | 100.0 | 否 | — | 4.0–5.0 × Metal Parts | 是 | 是 |
| Salvaged Motor | res://props/scavenge_loot/salvaged_motor.tscn | 小型 | 12.0 | 100.0 | 否 | — | 2.0–3.0 × Electronic Scrap, 5.0–6.0 × Metal Parts | 是 | 是 |
| Scrap Metal | res://props/scrap.tscn | 小型 | 1.0 | 100.0 | 否 | — | 3.0–5.0 × Metal Parts | 是 | 是 |
| Seat Cushion | res://props/scavenge_loot/seat_cushion.tscn | 小型 | 3.0 | 35.0 | 否 | — | 2.0–3.0 × Rubber & Plastic | 是 | 是 |
| Vending Machine Core | res://props/scavenge_loot/vending_machine_core.tscn | 大型 | 40.0 | 120.0 | 否 | — | 1.0–2.0 × Electronic Scrap, 5.0–7.0 × Metal Parts | 是 | 是 |

## 物品

| 名稱 | 場景路徑 | 尺寸 | 重量（kg） | 耐久度 | 設備 | 配方 | 回收產出 | 可存檔 | 有圖示 |
| --- | --- | --- | ---: | ---: | --- | --- | --- | --- | --- |
| Bandage | res://props/medical/bandage.tscn | 小型 | 0.1 | 20.0 | 否 | bandage（材料 1 × Chemicals, 2 × Rubber & Plastic、耗電 0.5、2.0 秒） | 0.0–1.0 × Rubber & Plastic | 是 | 是 |
| Battery | res://props/battery.tscn | 小型 | 15.0 | 100.0 | 否 | battery（材料 2 × Chemicals, 4 × Electronic Scrap, 6 × Metal Parts、耗電 2.0、6.0 秒） | 1.0–2.0 × Electronic Scrap, 1.0–2.0 × Metal Parts | 是 | 是 |
| Chemical Lightstick | res://props/lighting/chemical_lightstick.tscn | 小型 | 0.05 | 12.0 | 否 | — | 0.0–1.0 × Rubber & Plastic | 是 | 是 |
| Duct Tape | res://props/repair/duct_tape.tscn | 小型 | 0.3 | 20.0 | 否 | duct_tape（材料 1 × Chemicals, 2 × Rubber & Plastic、耗電 0.3、2.0 秒） | 1.0 × Rubber & Plastic | 是 | 是 |
| Electronic Compass | res://props/electronic_compass.tscn | 小型 | 0.45 | 100.0 | 否 | electronic_compass（材料 3 × Electronic Scrap, 2 × Metal Parts, 1 × Rubber & Plastic、耗電 1.0、4.0 秒） | 1.0 × Electronic Scrap, 1.0 × Metal Parts | 是 | 是 |
| Engine Repair Kit | res://props/engine_repair_kit.tscn | 小型 | 3.0 | 100.0 | 否 | engine_repair_kit（材料 1 × Electronic Scrap, 5 × Metal Parts、耗電 1.0、4.0 秒） | 1.0 × Metal Parts | 是 | 是 |
| Field Terminal | res://props/field_terminal.tscn | 小型 | 0.62 | 100.0 | 否 | field_terminal（材料 3 × Electronic Scrap, 2 × Metal Parts, 2 × Rubber & Plastic、耗電 1.0、4.0 秒） | 1.0–2.0 × Electronic Scrap, 1.0 × Metal Parts | 是 | 是 |
| First Aid Kit | res://props/medical/first_aid_kit.tscn | 小型 | 1.2 | 65.0 | 否 | — | 1.0–2.0 × Chemicals, 1.0 × Rubber & Plastic | 是 | 是 |
| Flashlight | res://props/flashlight.tscn | 小型 | 0.5 | 100.0 | 否 | flashlight（材料 2 × Electronic Scrap, 3 × Metal Parts, 1 × Rubber & Plastic、耗電 1.0、3.0 秒） | 1.0 × Electronic Scrap, 1.0 × Metal Parts | 是 | 是 |
| Gasoline Can | res://props/gas_can.tscn | 小型 | 5.0 | 100.0 | 否 | gasoline（材料 2 × Metal Parts, 5 × Unrefined Fuel、耗電 0.6、2.0 秒） | 0.0–1.0 × Metal Parts, 1.0–3.0 × Unrefined Fuel | 是 | 是 |
| Gasoline Can (Empty) | res://props/gas_can_empty.tscn | 小型 | 5.0 | 100.0 | 否 | — | 0.0–1.0 × Metal Parts | 是 | 是 |
| Ground Anchor | res://props/ground_anchor.tscn | 小型 | 11.0 | 200.0 | 否 | ground_anchor（材料 10 × Metal Parts、耗電 0.0、5.0 秒） | 4.0–6.0 × Metal Parts | 是 | 是 |
| Large Capacity Battery | res://props/battery_large.tscn | 大型 | 30.0 | 100.0 | 否 | battery_large（材料 4 × Chemicals, 8 × Electronic Scrap, 10 × Metal Parts、耗電 4.0、10.0 秒） | 1.0–2.0 × Electronic Scrap, 1.0–2.0 × Metal Parts | 是 | 是 |
| Oil Barrel | res://props/oil_barrel.tscn | 大型 | 20.0 | 100.0 | 否 | — | 0.0–1.0 × Electronic Scrap, 1.0–4.0 × Metal Parts, 10.0–20.0 × Unrefined Fuel | 是 | 是 |
| Painkillers | res://props/medical/painkillers.tscn | 小型 | 0.1 | 20.0 | 否 | — | 1.0 × Chemicals | 是 | 是 |
| Pistol | res://props/pistol.tscn | 小型 | 0.85 | 100.0 | 否 | pistol（材料 4 × Electronic Scrap, 12 × Metal Parts、耗電 3.0、8.0 秒） | 2.0 × Metal Parts | 是 | 是 |
| Pistol Ammo | res://props/pistol_ammo.tscn | 小型 | 0.32 | 60.0 | 否 | pistol_ammo（材料 2 × Chemicals, 4 × Metal Parts、耗電 1.0、3.0 秒） | 1.0 × Metal Parts | 是 | 是 |
| Player Body | res://props/printed_player.tscn | 大型 | 70.0 | 100.0 | 否 | printed_player（材料 10 × Electronic Scrap, 20 × Metal Parts, 10 × Unknown Material、耗電 5.0、20.0 秒） | 1.0–2.0 × Electronic Scrap, 4.0–6.0 × Metal Parts | 是 | 是 |
| Recovery Jack | res://props/recovery_jack.tscn | 小型 | 9.0 | 100.0 | 否 | recovery_jack（材料 8 × Metal Parts、耗電 0.0、5.0 秒） | 3.0–5.0 × Metal Parts | 是 | 是 |
| Remains | res://props/corpse.tscn | 大型 | 1.0 | 100.0 | 否 | — | 4.0–6.0 × Unknown Material, 1.0–2.0 × Unrefined Fuel | 是 | 是 |
| Road Flare | res://props/lighting/road_flare.tscn | 小型 | 0.3 | 25.0 | 否 | road_flare（材料 1 × Chemicals, 1 × Unrefined Fuel、耗電 0.3、2.0 秒） | 0.0–1.0 × Chemicals | 是 | 是 |
| Standard Engine | res://props/engine_standard.tscn | 大型 | 180.0 | 450.0 | 否 | engine_standard（材料 10 × Electronic Scrap, 30 × Metal Parts、耗電 8.0、20.0 秒） | 2.0–4.0 × Electronic Scrap, 8.0–12.0 × Metal Parts | 是 | 是 |
| Strike Dud | res://props/strike_dud.tscn | 大型 | 20.0 | 100.0 | 否 | — | 4.0–6.0 × Chemicals, 6.0–10.0 × Metal Parts | 是 | 是 |
| Survey Tablet | res://props/survey_tablet.tscn | 小型 | 0.6 | 100.0 | 否 | — | 1.0 × Electronic Scrap, 1.0 × Metal Parts | 是 | 是 |
| Tire Patch Kit | res://props/repair/tire_patch_kit.tscn | 小型 | 1.0 | 30.0 | 否 | tire_patch_kit（材料 1 × Chemicals, 1 × Metal Parts, 3 × Rubber & Plastic、耗電 0.5、3.0 秒） | 1.0–2.0 × Rubber & Plastic | 是 | 是 |
| Tomato Seeds | res://props/tomato_seeds.tscn | 小型 | 0.05 | 20.0 | 否 | — | — | 是 | 是 |
| Upgraded Engine | res://props/engine_upgraded.tscn | 大型 | 210.0 | 600.0 | 否 | engine_upgraded（材料 20 × Electronic Scrap, 50 × Metal Parts、耗電 12.0、30.0 秒） | 2.0–4.0 × Electronic Scrap, 8.0–12.0 × Metal Parts | 是 | 是 |
| Wheel | res://props/wheel.tscn | 小型 | 15.0 | 100.0 | 否 | wheel（材料 8 × Metal Parts, 2 × Rubber & Plastic、耗電 1.2、5.0 秒） | 2.0–3.0 × Metal Parts, 1.0–2.0 × Rubber & Plastic | 是 | 是 |
